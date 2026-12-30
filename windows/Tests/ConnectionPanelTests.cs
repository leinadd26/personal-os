using System.Windows;
using System.Windows.Controls;
using PersonalOS.Companion.Core.Cloud;
using PersonalOS.Companion.Panel;

namespace PersonalOS.Companion.Tests;

public sealed partial class PanelTests
{
    private static void SignIn(Stage stage, string password = "richtig")
    {
        stage.Model.OpenConnection.Execute(null);
        var page = stage.Page<SignInPage>();
        page.Email = "test@example.com";
        page.SetPassword(password);
        page.SignIn.Execute(null);
        Until(() => !stage.Model.IsBusy);
    }

    [Fact]
    public void ConnectingThisPc() => Show(stage =>
    {
        Assert.Equal("PC verbinden", stage.Model.Badge!.Text);
        stage.Shoot("20-nicht-verbunden");
        stage.Model.OpenConnection.Execute(null);
        var page = stage.Page<SignInPage>();
        Assert.False(page.SignIn.CanExecute(null));
        stage.Shoot("21-anmelden");
        stage.AssertNamed();

        // What is typed into the real field arrives, and is gone after a refusal.
        var box = Descendants((DependencyObject)stage.Window.Content).OfType<PasswordBox>().Single();
        box.Password = "falsch";
        page.Email = "test@example.com";
        Assert.True(page.SignIn.CanExecute(null));
        page.SignIn.Execute(null);
        Until(() => page.HasProblem);
        Assert.Equal(("", "E-Mail oder Passwort stimmt nicht."), (box.Password, page.Problem));
        Assert.False(page.SignIn.CanExecute(null));
        stage.Shoot("22-anmelden-falsch");

        box.Password = "richtig";
        page.SignIn.Execute(null);
        Until(() => stage.Model.Page is AllowPage);
        Assert.Equal("PC verbinden", stage.Model.Badge.Text);
        stage.Shoot("23-erlauben");
        stage.AssertNamed();
        stage.Page<AllowPage>().Allow.Execute(null);
        Assert.Equal("Wird verbunden …", stage.Page<PcPage>().Title);
        stage.Connection.Start();
        Until(() => stage.Page<PcPage>().Rows.Single().Detail == "Synchronisiert");
        Assert.Equal(("Dieser PC ist verbunden", "Verbunden"), (stage.Page<PcPage>().Title, stage.Model.Badge.Text));
        stage.Shoot("24-verbunden");
        stage.AssertNamed();

        stage.Page<PcPage>().Rows.Single().IsShared = false;
        Until(() => stage.Cloud.Previews.Count == 0);
        stage.Shoot("25-nicht-geteilt");
        stage.Page<PcPage>().Home.Execute(null);
        stage.Shoot("26-start-verbunden");

        stage.Model.OpenConnection.Execute(null);
        stage.Page<PcPage>().Disconnect.Execute(null);
        Assert.Equal("PC verbinden", stage.Model.Badge.Text);
        Until(() => stage.Cloud.Account is null);
        stage.Shoot("27-getrennt");
    });

    [Fact]
    public void CancellingThePermissionSignsOut() => Show(stage =>
    {
        stage.Connection.Start();
        SignIn(stage);
        stage.Page<AllowPage>().Cancel.Execute(null);
        Assert.IsType<HomePage>(stage.Model.Page);
        Until(() => stage.Cloud.Account is null);
        Assert.DoesNotContain("connect", stage.Cloud.Log);
    });

    [Theory]
    [InlineData(true, "Programmieren")]
    [InlineData(false, "Programmieren (PC)")]
    public void AnEqualNameBecomesAQuestion(bool isSame, string name) => Show(stage =>
    {
        stage.Cloud.Library.Add(new("arbeit", "Programmieren"));
        stage.Connection.Start();
        SignIn(stage);
        stage.Page<AllowPage>().Allow.Execute(null);
        var link = stage.Page<LinkPage>();
        if (isSame) stage.Shoot("28-zuordnen");
        stage.AssertNamed();
        // Later is possible too. Until then it is only here.
        stage.Model.GoBack();
        Until(() => stage.Model.Badge!.Text == "Zuordnung offen");
        Assert.Empty(stage.Cloud.Previews);
        if (isSame) stage.Shoot("29-zuordnung-offen");
        stage.Model.OpenConnection.Execute(null);
        (isSame ? stage.Page<LinkPage>().Link : stage.Page<LinkPage>().Separate).Execute(null);
        Until(() => stage.Cloud.Previews.Count == 1 && stage.Page<PcPage>().Rows.Single().Detail == "Synchronisiert");
        Assert.Equal((name, isSame ? 1 : 2), (stage.Page<PcPage>().Rows.Single().Name, stage.Cloud.Library.Count));
        Assert.Equal("Verbunden", stage.Model.Badge!.Text);
    });

    [Fact]
    public void OfflineAndWithoutTheExtensionItSaysSo() => Show(stage =>
    {
        stage.Connection.Start();
        SignIn(stage);
        stage.Page<AllowPage>().Allow.Execute(null);
        Until(() => stage.Page<PcPage>().IsConnected);
        stage.Cloud.Failure = CloudFailure.Offline;
        stage.Connection.WakeUp();
        Until(() => stage.Model.Badge!.Text == "Offline");
        stage.Shoot("30-offline");
        stage.Cloud.Failure = CloudFailure.NotPrepared;
        stage.Connection.WakeUp();
        Until(() => stage.Model.Badge!.Text == "Einrichtung offen");
        stage.Shoot("31-einrichtung-offen");
        stage.Cloud.Failure = CloudFailure.SignedOut;
        stage.Connection.WakeUp();
        Until(() => stage.Model.Badge!.Text == "Neu anmelden");
        stage.Model.OpenConnection.Execute(null);
        Assert.Contains("abgelaufen", stage.Page<SignInPage>().Text);
    });

    [Fact]
    public void AStartFromTheIPhoneAppearsInThePanel() => Show(stage =>
    {
        stage.Connection.Start();
        SignIn(stage);
        stage.Page<AllowPage>().Allow.Execute(null);
        Until(() => stage.Cloud.Previews.Count == 1);
        stage.Page<PcPage>().Home.Execute(null);
        stage.Relax();
        stage.Cloud.Ask(RemoteAction.Start, stage.Cloud.Previews.Keys.Single(), null);
        Until(() => stage.Page<HomePage>().IsActive);
        stage.Shoot("32-vom-iphone-gestartet");
        stage.Cloud.Ask(RemoteAction.EndRestore, null, stage.Model.Service.Session!.Id);
        Until(() => !stage.Page<HomePage>().IsActive);
        Assert.Equal(WindowState.Minimized, stage.Desktop[stage.Chrome].State);
    });
}
