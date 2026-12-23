using System.IO;
using System.Security.Cryptography;
using System.Text.Json;

namespace WWP;

internal static class AccountStorage
{
    private static readonly string Root = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "WWP", "Access");
    internal const string Login = "session.bin", Parent = "parent.bin";
    internal static bool Exists(string file) => File.Exists(Path.Combine(Root, file));
    internal static bool Forget()
    {
        try { File.Delete(Path.Combine(Root, Login)); return true; }
        catch (Exception) { return false; }
    }
    internal static T Read<T>(string file) where T : class
    {
        var bytes = ProtectedData.Unprotect(File.ReadAllBytes(Path.Combine(Root, file)),
            System.Text.Encoding.UTF8.GetBytes(file), DataProtectionScope.CurrentUser);
        try { return JsonSerializer.Deserialize<T>(bytes) ?? throw new InvalidDataException(); }
        finally { CryptographicOperations.ZeroMemory(bytes); }
    }
    internal static void Write<T>(string file, T record)
    {
        Directory.CreateDirectory(Root);
        var bytes = JsonSerializer.SerializeToUtf8Bytes(record);
        var temp = Path.Combine(Root, Path.GetRandomFileName());
        try
        {
            File.WriteAllBytes(temp, ProtectedData.Protect(bytes, System.Text.Encoding.UTF8.GetBytes(file), DataProtectionScope.CurrentUser));
            File.Move(temp, Path.Combine(Root, file), true);
        }
        finally { CryptographicOperations.ZeroMemory(bytes); File.Delete(temp); }
    }

    internal sealed record Gate(string Owner, byte[] Salt, byte[] Digest, int Attempts, DateTime Until)
    {
        private static byte[] Derive(string pin, byte[] salt) =>
            Rfc2898DeriveBytes.Pbkdf2(pin, salt, 600000, HashAlgorithmName.SHA256, 32);
        internal static Gate Create(string owner, string pin)
        {
            var salt = RandomNumberGenerator.GetBytes(16);
            return new(owner, salt, Derive(pin, salt), 0, DateTime.MinValue);
        }
        internal bool Verify(string pin)
        {
            if (Until > DateTime.UtcNow) return false;
            bool ok = CryptographicOperations.FixedTimeEquals(Digest, Derive(pin, Salt));
            int failures = ok ? 0 : Attempts + 1;
            Write(Parent, this with { Attempts = failures, Until = failures < 5 ? DateTime.MinValue :
                DateTime.UtcNow.AddSeconds(30 << Math.Min(failures - 5, 5)) });
            return ok;
        }
    }
}
