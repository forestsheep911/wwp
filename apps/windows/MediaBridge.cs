using System.IO;
using System.Net;
using System.Net.Http;
using System.Net.Http.Headers;
using System.Security.Cryptography;
using Microsoft.AspNetCore.Builder;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Http;
using Microsoft.Extensions.Logging;

namespace WWP;

// WPF MediaElement cannot attach the library's private session to range requests.
// Bind a random local path to one immutable asset for the lifetime of this playback.
internal sealed class MediaBridge : IAsyncDisposable
{
    private readonly Uri source;
    private readonly Lazy<Task<Uri>>? renewal;
    internal Exception? RenewalFailure => renewal?.IsValueCreated == true ? renewal.Value.Exception?.InnerException : null;
    private volatile PlaybackError? mediaFailure;
    internal PlaybackError? MediaFailure => mediaFailure;
    private readonly HttpClient upstream;
    private readonly bool ownsClient;
    private readonly WebApplication server;
    private readonly CancellationTokenSource stop = new();
    private readonly string path = "/" + Convert.ToHexString(RandomNumberGenerator.GetBytes(32)) + "/movie.mp4";

    public MediaBridge(Uri source, HttpClient? authenticated, Func<CancellationToken, Task<Uri>>? refresh = null)
    {
        this.source = source;
        // Concurrent range requests share one renewal, including its failure.
        if (refresh != null && authenticated == null)
            renewal = new Lazy<Task<Uri>>(() => refresh(stop.Token));
        ownsClient = authenticated == null;
        upstream = authenticated ?? new HttpClient(new HttpClientHandler { AllowAutoRedirect = false, UseCookies = false })
            { Timeout = TimeSpan.FromSeconds(18) };
        var builder = WebApplication.CreateEmptyBuilder(new WebApplicationOptions { Args = [] });
        builder.Logging.ClearProviders();
        builder.WebHost.UseKestrel(options =>
        {
            options.Listen(IPAddress.Loopback, 0);
            options.Limits.MaxConcurrentConnections = 12;
            options.Limits.MaxRequestBodySize = 0;
        });
        server = builder.Build();
        server.Run(Serve);
    }

    public async Task<Uri> Start(CancellationToken cancel)
    {
        await server.StartAsync(cancel);
        return new Uri(new Uri(server.Urls.Single()), path);
    }

    internal static bool AllowsRedirect(Uri initial, Uri next)
    {
        if (next.UserInfo.Length != 0 || next.Fragment.Length != 0) return false;
#if CATALOG_CHECKS
        if (initial.IsLoopback && next.GetLeftPart(UriPartial.Authority) == initial.GetLeftPart(UriPartial.Authority))
            return true;
#endif
        if (next.Scheme != Uri.UriSchemeHttps || !next.IsDefaultPort) return false;
        var host = next.IdnHost.ToLowerInvariant();
        return host == initial.IdnHost.ToLowerInvariant() ||
            host.EndsWith(".notion.so", StringComparison.Ordinal) ||
            host.EndsWith(".notion.site", StringComparison.Ordinal) ||
            host.EndsWith(".notion-static.com", StringComparison.Ordinal) ||
            host.EndsWith(".notionusercontent.com", StringComparison.Ordinal) ||
            (host.StartsWith("prod-files-secure.s3.", StringComparison.Ordinal) &&
             host.EndsWith(".amazonaws.com", StringComparison.Ordinal));
    }

    private async Task<HttpResponseMessage> ReadRange(Uri initial, RangeHeaderValue? range, CancellationToken cancel)
    {
        var target = initial;
        for (int hop = 0; ; hop++)
        {
            using var message = new HttpRequestMessage(HttpMethod.Get, target);
            message.Headers.Range = range;
            var result = await upstream.SendAsync(message, HttpCompletionOption.ResponseHeadersRead, cancel);
            if (!ownsClient || (int)result.StatusCode is not (301 or 302 or 303 or 307 or 308)) return result;
            using (result)
            {
                if (hop >= 4 || result.Headers.Location is not Uri location ||
                    !Uri.TryCreate(target, location, out var next) || !AllowsRedirect(initial, next))
                    throw new HttpRequestException("Invalid media redirect");
                target = next;
            }
        }
    }

    private async Task<HttpResponseMessage> Read(RangeHeaderValue? range, CancellationToken cancel)
    {
        if (renewal?.IsValueCreated == true)
            return await ReadRange(await renewal.Value.WaitAsync(cancel), range, cancel);
        var first = await ReadRange(source, range, cancel);
        if (renewal == null || first.StatusCode is not (HttpStatusCode.Forbidden or HttpStatusCode.Unauthorized or HttpStatusCode.Gone))
            return first;
        first.Dispose();
        cancel.ThrowIfCancellationRequested();
        return await ReadRange(await renewal.Value.WaitAsync(cancel), range, cancel);
    }

    private async Task Serve(HttpContext context)
    {
        var request = context.Request;
        var response = context.Response;
        if (request.Host.Host != "127.0.0.1" || request.Path.Value != path || request.QueryString.HasValue ||
            request.Method is not ("GET" or "HEAD") || request.Headers.ContainsKey("Origin"))
        {
            response.StatusCode = 404;
            return;
        }
        using var linked = CancellationTokenSource.CreateLinkedTokenSource(stop.Token, context.RequestAborted);
        var cancel = linked.Token;
        RangeHeaderValue? requested = null;
        if (request.Headers.TryGetValue("Range", out var header))
        {
            if (!RangeHeaderValue.TryParse(header.ToString(), out var range) || range.Unit != "bytes" ||
                range.Ranges.Count != 1 || range.Ranges.Single().From == null)
            {
                response.StatusCode = 416;
                return;
            }
            requested = range;
        }
        try
        {
            using var result = await Read(requested, cancel);
            if (result.StatusCode is not (HttpStatusCode.OK or HttpStatusCode.PartialContent))
            {
                if (result.StatusCode == HttpStatusCode.TooManyRequests)
                    mediaFailure = new PlaybackError("请求过于频繁，请稍后重试。");
                response.StatusCode = result.StatusCode == HttpStatusCode.RequestedRangeNotSatisfiable ? 416 : 502;
                return;
            }
            var headers = result.Content.Headers;
            var start = requested?.Ranges.Single().From ?? 0;
            if ((result.StatusCode == HttpStatusCode.PartialContent && headers.ContentRange?.From != start)
                || (result.StatusCode == HttpStatusCode.OK && start > 0))
            {
                response.StatusCode = 502;
                return;
            }
            response.StatusCode = (int)result.StatusCode;
            response.Headers.CacheControl = "private, no-store";
            response.Headers.AcceptRanges = "bytes";
            response.Headers.XContentTypeOptions = "nosniff";
            response.ContentType = headers.ContentType?.MediaType is string type && type.StartsWith("video/") ? type : "video/mp4";
            response.ContentLength = headers.ContentLength;
            if (headers.ContentRange != null) response.Headers.ContentRange = headers.ContentRange.ToString();
            if (request.Method == "HEAD") return;
            using var stream = await result.Content.ReadAsStreamAsync(cancel);
            var buffer = new byte[65536];
            while (true)
            {
                linked.CancelAfter(TimeSpan.FromSeconds(30));
                var count = await stream.ReadAsync(buffer, cancel);
                linked.CancelAfter(Timeout.InfiniteTimeSpan);
                if (count == 0) break;
                await response.Body.WriteAsync(buffer.AsMemory(0, count), cancel);
            }
        }
        catch (Exception e) when (e is HttpRequestException or OperationCanceledException or IOException or PlaybackError or SessionExpired or System.Text.Json.JsonException)
        {
            if (response.HasStarted) context.Abort();
            else response.StatusCode = 502;
        }
    }

    public async ValueTask DisposeAsync()
    {
        stop.Cancel();
        try { await server.StopAsync(); }
        finally
        {
            await server.DisposeAsync();
            stop.Dispose();
            if (ownsClient) upstream.Dispose();
        }
    }
}
