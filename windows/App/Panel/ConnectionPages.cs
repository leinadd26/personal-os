using System.Collections.ObjectModel;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using PersonalOS.Companion.Core.Cloud;

namespace PersonalOS.Companion.Panel;

/// <summary>The button at the top right. It never claims more than what is true.</summary>
public sealed class ConnectionBadge(Connection connection) : Observable
{
    private bool HasQuestion => connection.Status == ConnectionStatus.Connected && connection.Sharings.Any(s => s.Kind == SharingKind.Question);
    public bool IsConnected => connection.Status == ConnectionStatus.Connected && !HasQuestion;
    public bool NeedsAttention => HasQuestion || connection.Status is ConnectionStatus.Expired or ConnectionStatus.NotPrepared;
    public bool IsQuiet => connection.Status is ConnectionStatus.Offline or ConnectionStatus.Connecting;

    public string Text => HasQuestion ? "Zuordnung offen" : connection.Status switch
    {
        ConnectionStatus.Connected => "Verbunden",
        ConnectionStatus.Connecting => "Verbindet …",
        ConnectionStatus.Offline => "Offline",
        ConnectionStatus.Expired => "Neu anmelden",
        ConnectionStatus.NotPrepared => "Einrichtung offen",
        _ => "PC verbinden",
    };

    public void Update() => Changed(nameof(Text), nameof(IsConnected), nameof(NeedsAttention), nameof(IsQuiet));
}

/// <summary>Signing in with the existing account. The password goes to the server once and is kept nowhere.</summary>
public sealed class SignInPage : Page
{
    private readonly bool isExpired;
    private string email = "", password = "";
    private string? problem;
    private bool isWorking;

    public SignInPage(PanelModel panel) : base(panel)
    {
        isExpired = panel.Connection!.Status == ConnectionStatus.Expired;
        SignIn = new Do(() => _ = Run(), () => !panel.IsBusy && Email.Trim() != "" && password != "");
    }

    public event Action? Cleared;

    public ICommand SignIn { get; }
    public string Text => isExpired ? "Deine Anmeldung ist abgelaufen. Melde dich noch einmal an." : "Melde dich mit deinem Personal-OS-Konto an.";
    public string SignInText => isWorking ? "Wird angemeldet …" : "Anmelden";
    public string? Problem { get => problem; private set { if (Set(ref problem, value)) Changed(nameof(HasProblem)); } }
    public bool HasProblem => Problem is not null;

    public string Email
    {
        get => email;
        set { if (Set(ref email, value)) CommandManager.InvalidateRequerySuggested(); }
    }

    public void SetPassword(string value)
    {
        password = value;
        CommandManager.InvalidateRequerySuggested();
    }

    private async Task Run()
    {
        if (!SignIn.CanExecute(null)) return;
        Problem = null;
        isWorking = true;
        Changed(nameof(SignInText));
        try
        {
            await Panel.WhileBusy(() => Panel.Connection!.SignIn(Email, password));
            Cleared?.Invoke();
            password = "";
            Panel.ShowConnection();
        }
        catch (CloudException error)
        {
            if (error.Failure == CloudFailure.WrongCredentials) Cleared?.Invoke();
            Problem = error.Failure switch
            {
                CloudFailure.WrongCredentials => "E-Mail oder Passwort stimmt nicht.",
                CloudFailure.Offline => "Der Server ist gerade nicht erreichbar. Prüfe deine Internetverbindung und versuch es noch einmal.",
                _ => "Die Anmeldung hat nicht geklappt. Versuch es noch einmal.",
            };
        }
        finally
        {
            isWorking = false;
            Changed(nameof(SignInText));
        }
    }
}

/// <summary>A password box can't be bound, for good reason. This hands what was typed to its page and nothing else.</summary>
public static class Password
{
    public static readonly DependencyProperty PageProperty = DependencyProperty.RegisterAttached("Page", typeof(SignInPage), typeof(Password), new(null, (target, change) =>
    {
        if (target is not PasswordBox box || change.NewValue is not SignInPage page) return;
        box.PasswordChanged += (_, _) => page.SetPassword(box.Password);
        page.Cleared += box.Clear;
    }));

    public static SignInPage? GetPage(DependencyObject target) => (SignInPage?)target.GetValue(PageProperty);
    public static void SetPage(DependencyObject target, SignInPage? value) => target.SetValue(PageProperty, value);
}

/// <summary>The permission. Without it nothing is shared and nothing can be controlled.</summary>
public sealed class AllowPage : Page
{
    public AllowPage(PanelModel panel) : base(panel)
    {
        Rows = [.. panel.Service.Workspaces.Select(w => new Row(w))];
        Allow = new Do(() =>
        {
            panel.Connection!.Allow(Rows.Where(r => r.IsShared).Select(r => r.Id).ToHashSet());
            panel.ShowConnection();
        });
        Cancel = new Do(() =>
        {
            panel.Connection!.Disconnect();
            panel.ShowHome();
        });
    }

    public IReadOnlyList<Row> Rows { get; }
    public bool IsEmpty => Rows.Count == 0;
    public ICommand Allow { get; }
    public ICommand Cancel { get; }

    public sealed class Row(Workspace workspace) : Observable
    {
        private bool isShared = true;
        public Guid Id => workspace.Id;
        public string Name => workspace.Name;
        public string Detail => "Vorschau auf iPhone und iPad teilen";
        public bool IsShared { get => isShared; set => Set(ref isShared, value); }
    }
}

/// <summary>The library has something of the same name. Asked once for each, never decided by itself.</summary>
public sealed class LinkPage : Page
{
    public LinkPage(PanelModel panel, Sharing question) : base(panel)
    {
        Id = question.Workspace.Id;
        var target = question.Target!;
        Name = question.Workspace.Name;
        Text = $"In deiner Bibliothek gibt es schon einen Workspace namens „{target.Name}“{(target.IsArchived ? ", der archiviert ist" : "")}. Ist das derselbe?";
        LinkText = $"Mit „{target.Name}“ verknüpfen";
        LinkDetail = target.IsArchived
            ? "Er bleibt archiviert. Zum Starten holst du ihn auf dem iPad aus dem Archiv."
            : "Vorlagen und Blöcke bleiben erhalten. Die Anordnung kommt von diesem PC.";
        Link = new Do(() => Decide(true));
        Separate = new Do(() => Decide(false));

        void Decide(bool isSame)
        {
            panel.Connection!.Decide(Id, target, isSame);
            panel.ShowConnection();
        }
    }

    public Guid Id { get; }
    public string Name { get; }
    public string Text { get; }
    public string LinkText { get; }
    public string LinkDetail { get; }
    public ICommand Link { get; }
    public ICommand Separate { get; }
}

public sealed class PcPage : Page
{
    public PcPage(PanelModel panel) : base(panel)
    {
        Home = new Do(() => panel.ShowHome());
        Disconnect = new Do(() =>
        {
            panel.Connection!.Disconnect();
            panel.ShowHome(new("PC getrennt. Deine Workspaces bleiben auf diesem PC."));
        }, () => !panel.IsBusy);
        Update();
    }

    private Connection Connection => Panel.Connection!;
    public ObservableCollection<Row> Rows { get; } = [];
    public bool IsEmpty => Rows.Count == 0;
    public ICommand Home { get; }
    public ICommand Disconnect { get; }
    public bool IsConnected => Connection.Status == ConnectionStatus.Connected;
    public string Account => $"Angemeldet als {Connection.Email}";

    public string Title => Connection.Status switch
    {
        ConnectionStatus.Connected => "Dieser PC ist verbunden",
        ConnectionStatus.Connecting => "Wird verbunden …",
        ConnectionStatus.NotPrepared => "Fast fertig",
        _ => "Gerade offline",
    };

    public string Text => Connection.Status switch
    {
        ConnectionStatus.Connected => "Die Steuerung über dein iPhone ist aktiv.",
        ConnectionStatus.Connecting => "Das dauert nur einen Moment.",
        ConnectionStatus.NotPrepared => "In deiner Datenbank fehlt noch die Erweiterung für PCs. Sobald sie eingerichtet ist, verbindet sich dieser PC von selbst.",
        _ => "Der PC verbindet sich von selbst wieder. Deine Workspaces funktionieren hier weiter.",
    };

    public void Update()
    {
        var sharings = Connection.Sharings;
        if (Rows.Select(r => r.Id).SequenceEqual(sharings.Select(s => s.Workspace.Id)))
            foreach (var (row, sharing) in Rows.Zip(sharings)) row.Update(sharing);
        else
        {
            Rows.Clear();
            foreach (var sharing in sharings) Rows.Add(new(Panel, sharing));
        }
        Changed(nameof(Title), nameof(Text), nameof(IsConnected), nameof(IsEmpty), nameof(Account));
    }

    public sealed class Row(PanelModel panel, Sharing sharing) : Observable
    {
        public Guid Id => sharing.Workspace.Id;
        public string Name => sharing.Workspace.Name;
        public bool IsQuestion => sharing.Kind == SharingKind.Question;
        public bool IsChoice => !IsQuestion;
        public ICommand Ask { get; } = new Do(() => panel.ShowConnection());

        public string Detail => sharing.Kind switch
        {
            SharingKind.Shared => "Synchronisiert",
            SharingKind.Private => "Bleibt nur auf diesem PC",
            SharingKind.Archived => "In der Bibliothek archiviert",
            SharingKind.Question => "Gibt es in der Bibliothek schon",
            _ => panel.Connection!.Status == ConnectionStatus.Connected ? "Wird synchronisiert …" : "Wird später synchronisiert",
        };

        public bool IsShared
        {
            get => sharing.Kind != SharingKind.Private;
            set => panel.Connection!.SetShared(Id, value);
        }

        public void Update(Sharing now)
        {
            sharing = now;
            Changed(nameof(Name), nameof(IsQuestion), nameof(IsChoice), nameof(Detail), nameof(IsShared));
        }
    }
}
