using PersonalOS.Companion.Panel;

namespace PersonalOS.Companion.Tests;

/// <summary>The editor in the panel.</summary>
public sealed partial class PanelTests
{
    private static void GiveTabs(Stage stage, int others = 3)
    {
        stage.Desktop.Tabs = new()
        {
            [stage.Chrome] = [.. Enumerable.Range(1, others).Select(i => stage.Desktop.Tab($"https://www.seite{i}.example/x", $"Seite {i}")), stage.Desktop.Tab("chrome://settings/", "Einstellungen"),
                stage.Desktop.Tab("https://kurs.example/teil-3/listen", "Onlinekurs · Lektion 4", isActive: true), stage.Desktop.Tab("https://kurs.example/uebersicht", "Kursübersicht mit einem ziemlich langen Titel, der nicht passt")],
        };
    }

    private static TabPage OpenTabs(Stage stage, SavePage.Row row, int option)
    {
        row.Target.Options[option].Choose.Execute(null);
        var page = stage.Page<TabPage>();
        Until(() => !page.IsLoading);
        return page;
    }

    [Fact]
    public void AWorkspaceIsEditedWithoutItsWindows() => Show(stage =>
    {
        var before = stage.Model.Service.Workspaces.Single();
        stage.Desktop.Close(stage.Code);
        stage.Desktop.Minimize(stage.Chrome);
        stage.Open("Editor", "Neue Notiz", new(500, 300, 700, 500));
        stage.Model.Refresh();
        stage.Shoot("30-start-mit-bearbeiten");
        stage.AssertNamed();
        stage.Page<HomePage>().Edit.Execute(null);
        var editor = stage.Page<SavePage>();
        Assert.Equal(("Workspace bearbeiten", "Programmieren", "Änderungen speichern"), (editor.Title, editor.Name, editor.SaveText));
        Assert.Equal(before.Windows.Select(w => w.AppName), editor.Rows.Select(r => r.AppName));
        Assert.False(editor.Save.CanExecute(null));
        stage.Shoot("31-bearbeiten");
        stage.AssertNamed();

        // Leaving throws the draft away.
        editor.Name = "Anders";
        editor.Rows[0].IsIncluded = false;
        editor.Back.Execute(null);
        Assert.Same(before, stage.Model.Service.Workspaces.Single());

        stage.Page<HomePage>().Edit.Execute(null);
        editor = stage.Page<SavePage>();
        Assert.Equal("Programmieren", editor.Name);
        editor.Name = "Schreiben";
        editor.Add.Execute(null);
        editor.Addable.Single(r => r.AppName == "Editor").IsIncluded = true;
        // Closing the panel by accident loses nothing.
        stage.Model.Refresh();
        Assert.True(editor.Addable.Single(r => r.AppName == "Editor").IsIncluded);
        stage.Shoot("32-ergaenzt");
        editor.Save.Execute(null);
        var saved = stage.Model.Service.Workspaces.Single();
        Assert.Equal((before.Id, "Schreiben", 3), (saved.Id, saved.Name, saved.Windows.Count));
        Assert.Equal(before.Windows, saved.Windows.Skip(1));
        Assert.Equal("Schreiben", stage.Page<HomePage>().Name);
        stage.Shoot("33-geaendert");
    });

    [Fact]
    public void ANewArrangementIsShownFirst() => Show(stage =>
    {
        var before = stage.Model.Service.Workspaces.Single();
        stage.Desktop.Drag(stage.Code, new(0, 0, 960, 1152));
        stage.Desktop.Drag(stage.Chrome, new(960, 0, 960, 1152));
        stage.Page<HomePage>().Edit.Execute(null);
        var editor = stage.Page<SavePage>();
        Assert.All(editor.Picture.Layout.Monitors, m => Assert.Single(m.Windows));
        editor.Rearrange.Execute(null);
        Assert.Equal(2, editor.Picture.Layout.Monitors.Single(m => m.IsPrimary).Windows.Count);
        Assert.Same(before, stage.Model.Service.Workspaces.Single());
        stage.Shoot("34-neue-anordnung");
        editor.KeepArrangement.Execute(null);
        Assert.False(editor.Save.CanExecute(null));
        editor.Rearrange.Execute(null);
        editor.Save.Execute(null);
        var saved = stage.Model.Service.Workspaces.Single();
        Assert.Equal((before.Id, before.Revision + 1), (saved.Id, saved.Revision));
        Assert.All(saved.Windows, w => Assert.Equal(FakeDesktop.Main.Id, w.MonitorId));
        Assert.Equal(before.Windows.Select(w => w.Id).Order(), saved.Windows.Select(w => w.Id).Order());
    });

    [Fact]
    public void ACourseIsChosenFromTheOpenTabs() => Show(stage =>
    {
        GiveTabs(stage, others: 12);
        stage.Page<HomePage>().Edit.Execute(null);
        var editor = stage.Page<SavePage>();
        var row = editor.Rows.Single(r => r.AppName == "Google Chrome");
        Assert.False(editor.Rows.Single(r => r.AppName != "Google Chrome").Target.IsVisible);
        Assert.True(row.Target.Options[0].IsSelected);
        var tabs = OpenTabs(stage, row, 2);
        Assert.Equal(("Onlinekurs · Lektion 4", "kurs.example", true), (tabs.Tabs[0].Title, tabs.Tabs[0].Domain, tabs.Tabs[0].IsInFront));
        // Chrome's own pages can't be opened again.
        Assert.DoesNotContain(tabs.Tabs, t => t.Title == "Einstellungen");
        Assert.True(tabs.CanSearch);
        stage.Shoot("35-tab-waehlen");
        stage.AssertNamed();
        tabs.Search = "kurs über";
        Assert.StartsWith("Kursübersicht", Assert.Single(tabs.Tabs).Title);
        tabs.Search = "nichts davon";
        Assert.True(tabs.IsEmpty);
        stage.Shoot("36-tab-suche-leer");
        // Back leads to the draft, not to the start.
        tabs.Back.Execute(null);
        Assert.Same(editor, stage.Model.Page);
        Assert.True(row.Target.Options[0].IsSelected);

        tabs = OpenTabs(stage, row, 2);
        tabs.Tabs[0].Choose.Execute(null);
        Assert.True(row.Target.Options[2].IsSelected);
        Assert.Equal("Onlinekurs · Lektion 4 · kurs.example", row.Target.Text);
        stage.Shoot("37-kurs-gewaehlt");
        stage.AssertNamed();
        // Nothing is linked before it is saved.
        Assert.Empty(stage.Desktop.Pages);
        stage.Desktop.LinkAnswer = LinkResult.NeedsAccess;
        editor.Save.Execute(null);
        Until(() => stage.Page<HomePage>().Notice?.Details is not null);
        var (_, _, page, tab) = Assert.Single(stage.Desktop.Pages, p => p.What == "link");
        Assert.Equal((PageKind.Course, "https://kurs.example/teil-3/listen"), (page.Kind, page.Url));
        Assert.Equal(stage.Desktop.Tabs![stage.Chrome].Single(t => t.IsActive).Id, tab!.Tab);
        Assert.Equal(["Chrome fragt noch, ob das Lesezeichen auf kurs.example erscheinen darf."], stage.Page<HomePage>().Notice!.Details!);
        stage.Shoot("38-kurs-gespeichert");

        // The same page chosen again keeps the course and everything read in it.
        var service = stage.Model.Service;
        service.Record(page.Id, ReadingChange.Saved, page.Url, page.Title, new(900, 4000));
        stage.Page<HomePage>().Edit.Execute(null);
        editor = stage.Page<SavePage>();
        tabs = OpenTabs(stage, editor.Rows.Single(r => r.AppName == "Google Chrome"), 2);
        tabs.Tabs[0].Choose.Execute(null);
        editor.Save.Execute(null);
        var kept = Assert.Single(service.Courses);
        Assert.Equal((page.Id, 900.0), (kept.Id, kept.Spot!.Y));
    });

    [Fact]
    public void OldTabsStayUntilSomethingElseIsSaved() => Show(stage =>
    {
        GiveTabs(stage);
        var service = stage.Model.Service;
        var first = service.Workspaces.Single();
        service.Edit(new(first.Id, null, null, [.. first.Windows.Select(w => w.AppName == "Google Chrome" ? new DraftWindow(w with { Content = new(Tabs: ["https://a.example/", "https://b.example/"]) }, HasNewContent: true) : new(w))]));
        stage.Model.Refresh();
        stage.Page<HomePage>().Edit.Execute(null);
        var editor = stage.Page<SavePage>();
        var target = editor.Rows.Single(r => r.AppName == "Google Chrome").Target;
        Assert.DoesNotContain(target.Options, o => o.IsSelected);
        Assert.Equal("Bisher: 2 Tabs. Sie bleiben, bis du etwas anderes wählst.", target.Text);
        stage.Shoot("39-bisherige-tabs");
        target.Options[0].Choose.Execute(null);
        Assert.Equal("Ersetzt beim Speichern 2 Tabs.", target.Text);
        target.TakeBack.Execute(null);
        Assert.False(editor.Save.CanExecute(null));
        OpenTabs(stage, editor.Rows.Single(r => r.AppName == "Google Chrome"), 1).Tabs[0].Choose.Execute(null);
        Assert.Equal("Ersetzt beim Speichern 2 Tabs.", target.Warning);
        stage.Shoot("40-tabs-ersetzen");
        Assert.Equal(2, service.Workspaces.Single().Windows.Single(w => w.AppName == "Google Chrome").Content!.Tabs!.Count);
        editor.Save.Execute(null);
        var content = service.Workspaces.Single().Windows.Single(w => w.AppName == "Google Chrome").Content!;
        Assert.Equal((null, PageKind.Fixed), (content.Tabs, content.Page!.Kind));

        // Saving the arrangement over it takes the page along.
        stage.Page<HomePage>().Save.Execute(null);
        var replace = stage.Page<SavePage>();
        replace.Name = "Programmieren";
        Assert.Null(replace.ReplaceNote);
        replace.Rows.Single(r => r.AppName == "Google Chrome").IsIncluded = false;
        Assert.Equal("„Onlinekurs · Lektion 4“ gehört danach nicht mehr dazu.", replace.ReplaceNote);
        stage.Shoot("41-ersetzen-hinweis");
        replace.Rows.Single(r => r.AppName == "Google Chrome").IsIncluded = true;
        replace.Replace.Execute(null);
        Assert.Equal(content.Page, service.Workspaces.Single().Windows.Single(w => w.AppName == "Google Chrome").Content!.Page);
    });

    [Fact]
    public void MissingHelpIsGivenWhereItIsNeeded() => Show(stage =>
    {
        stage.Page<HomePage>().Edit.Execute(null);
        var editor = stage.Page<SavePage>();
        var row = editor.Rows.Single(r => r.AppName == "Google Chrome");
        var tabs = OpenTabs(stage, row, 1);
        Assert.Equal(("Chrome braucht dafür einmal die Erweiterung von Personal OS.", 3), (tabs.Problem, tabs.Steps.Count));
        stage.Shoot("42-ohne-erweiterung");
        stage.AssertNamed();
        stage.Desktop.HasOldExtension = true;
        tabs.Again.Execute(null);
        Until(() => tabs.Problem == "Die Erweiterung in Chrome ist noch die alte.");
        stage.Shoot("43-alte-erweiterung");
        stage.Desktop.HasOldExtension = false;

        // Two windows, and nobody can say which one it is: then it is asked.
        GiveTabs(stage);
        var other = stage.Open("Google Chrome", "Mail - Google Chrome", new(0, 0, 900, 900));
        stage.Desktop.Tabs![other] = [stage.Desktop.Tab("https://mail.example/", "Mail", true)];
        stage.Desktop.Unclear.UnionWith([stage.Chrome, other]);
        stage.Model.Refresh();
        Until(() => tabs.IsChoosingWindow);
        Assert.Equal(["Onlinekurs · Lektion 4", "Mail"], tabs.Windows.Select(w => w.Title));
        stage.Shoot("44-welches-fenster");
        tabs.Windows[1].Choose.Execute(null);
        Assert.Equal("Mail", Assert.Single(tabs.Tabs).Title);
        Assert.True(tabs.HasOtherWindows);

        stage.Desktop.Tabs = null;
        stage.Desktop.Close(stage.Chrome);
        stage.Desktop.Close(other);
        tabs.Again.Execute(null);
        Until(() => tabs.Problem?.StartsWith("Chrome ist gerade nicht geöffnet") == true);
        Assert.Empty(tabs.Steps);
    });
}
