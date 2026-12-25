using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;

namespace WWP;

internal sealed class ParentWindow : Window
{
    internal string Selection { get; private set; } = "";

    internal ParentWindow(CatalogClient source, string owner, string origin)
    {
        Title = "专区";
        Width = 380;
        SizeToContent = SizeToContent.Height;
        ResizeMode = ResizeMode.NoResize;
        WindowStartupLocation = WindowStartupLocation.CenterOwner;
        ShowInTaskbar = false;
        Background = new SolidColorBrush(Color.FromRgb(24, 25, 28));
        Foreground = Brushes.White;
        var panel = new StackPanel { Margin = new Thickness(24) };
        Content = panel;
        var cancel = new CancellationTokenSource();
        void Leave(object? sender, EventArgs args) => Close();
        Application.Current.Deactivated += Leave;
        Closed += (_, _) => { Application.Current.Deactivated -= Leave; cancel.Cancel(); };
        var close = new Button { Content = "取消", IsCancel = true };
        void Label(string text) => panel.Children.Add(new TextBlock { Text = text, Margin = new Thickness(4,10,4,4) });
        void Choose()
        {
            panel.Children.Clear();
            Label("选择专区");
            foreach (var area in source.Areas)
            {
                var button = new Button { Content = area };
                button.Click += (_, _) => { Selection = area; DialogResult = true; };
                panel.Children.Add(button);
            }
            panel.Children.Add(close);
        }

        void Form(bool setup)
        {
            panel.Children.Clear();
            var email = new TextBox();
            var password = new PasswordBox();
            var pin = new PasswordBox { MaxLength = 6 };
            var repeat = new PasswordBox { MaxLength = 6 };
            if (setup)
            {
                Label("当前账号邮箱"); panel.Children.Add(email);
                Label("当前账号密码");
                panel.Children.Add(password);
            }
            Label(setup ? "设置 6 位家长 PIN" : "输入 6 位家长 PIN");
            panel.Children.Add(pin);
            if (setup) { Label("再次输入 PIN"); panel.Children.Add(repeat); }
            var status = new TextBlock { Foreground = Brushes.Salmon, TextWrapping = TextWrapping.Wrap };
            panel.Children.Add(status);
            var submit = new Button { Content = setup ? "验证账号并保存" : "解锁", IsDefault = true };
            panel.Children.Add(submit);
            if (!setup)
            {
                var reset = new Button { Content = "忘记 PIN" };
                reset.Click += (_, _) => Form(true);
                panel.Children.Add(reset);
            }
            panel.Children.Add(close);
            submit.Click += async (_, _) =>
            {
                if (!panel.IsEnabled) return;
                string code = pin.Password;
                if (code.Length != 6 || !code.All(char.IsAsciiDigit) || (setup && repeat.Password != code))
                { status.Text = "请检查 6 位数字 PIN。"; return; }
                panel.IsEnabled = false;
                try
                {
                    if (setup)
                    {
                        if (string.IsNullOrWhiteSpace(email.Text) || password.Password.Length == 0)
                        { status.Text = "请输入账号邮箱和密码。"; return; }
                        using var check = new CatalogClient(origin);
                        await check.Login(email.Text.Trim(), password.Password, cancel.Token);
                        bool same = check.AccountKey == owner;
                        await check.Logout();
                        if (cancel.IsCancellationRequested) return;
                        if (!same || (AccountStorage.Exists(AccountStorage.Parent) &&
                            AccountStorage.Read<AccountStorage.Gate>(AccountStorage.Parent).Owner != owner))
                        { status.Text = "请使用设置 PIN 的家长账号。"; return; }
                        AccountStorage.Write(AccountStorage.Parent, AccountStorage.Gate.Create(owner, code));
                    }
                    else
                    {
                        var gate = AccountStorage.Read<AccountStorage.Gate>(AccountStorage.Parent);
                        if (gate.Until > DateTime.UtcNow) { status.Text = "尝试次数过多，请稍后再试。"; return; }
                        if (!gate.Verify(code)) { pin.Clear(); status.Text = "PIN 错误。"; return; }
                    }
                    Choose();
                }
                catch (Exception) { status.Text = "验证失败，请检查账号或稍后重试。"; }
                finally { panel.IsEnabled = true; }
            };
        }
        Form(!AccountStorage.Exists(AccountStorage.Parent));
    }
}
