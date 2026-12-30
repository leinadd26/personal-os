namespace PersonalOS.Companion.Tests;

public class MatchingTests
{
    private readonly FakeDesktop desktop = FakeDesktop.WithTwoMonitors();

    private IReadOnlyList<SavedWindow> SaveAndReboot()
    {
        var saved = Arrangement.Capture(desktop.Read());
        desktop.Reboot();
        return saved;
    }

    private IReadOnlyList<WindowMatch> Match(IReadOnlyList<SavedWindow> saved, Dictionary<Guid, WindowKey>? chosen = null) => Matching.Match(saved, desktop.Read().Windows, chosen);

    [Fact]
    public void TheVerySameWindowIsFoundWhateverItShows()
    {
        var first = desktop.Open("Chrome", "Kurs", new(0, 0, 900, 900));
        var second = desktop.Open("Chrome", "Mail", new(900, 0, 900, 900));
        var saved = Arrangement.Capture(desktop.Read());
        desktop.Rename(first, "Mail");
        desktop.Rename(second, "Kurs");
        var match = Match(saved);
        Assert.All(match, m => Assert.Equal(MatchKind.Found, m.Kind));
        Assert.Equal(first, match.Single(m => m.Saved.Title == "Kurs").Window!.Key);
    }

    [Fact]
    public void AfterARestartTitlesTellWindowsOfOneProgramApart()
    {
        desktop.Open("Code", "main.cs - PersonalOS - Code", new(-1920, 0, 960, 1200));
        desktop.Open("Code", "index.ts - Website - Code", new(-960, 0, 960, 1200));
        var match = Match(SaveAndReboot());
        Assert.All(match, m => Assert.Equal((MatchKind.Found, m.Saved.Title), (m.Kind, m.Window!.Title)));
    }

    [Fact]
    public void TheOnlyWindowOfAProgramIsClear()
    {
        var key = desktop.Open("Chrome", "Lektion 4", new(0, 0, 900, 900));
        desktop.Rename(key, "Lektion 5");
        Assert.Equal(MatchKind.Found, Assert.Single(Match(SaveAndReboot())).Kind);
    }

    [Fact]
    public void SeveralPossibleWindowsAreAQuestionWithASuggestion()
    {
        desktop.Open("Chrome", "Kurs Lektion 4", new(0, 0, 900, 900));
        var saved = Arrangement.Capture(desktop.Read());
        desktop.Close(desktop.Read().Windows[0].Key);
        var likely = desktop.Open("Chrome", "Kurs Lektion 5", new(0, 0, 900, 900));
        desktop.Open("Chrome", "Mail", new(0, 0, 900, 900));
        var match = Assert.Single(Match(saved));
        Assert.Equal(MatchKind.Unsure, match.Kind);
        Assert.Equal(likely, match.Window!.Key);
        Assert.Equal(2, match.Candidates.Count);
    }

    [Fact]
    public void TwoWithTheSameTitleAreNeverGuessed()
    {
        desktop.Open("Editor", "Unbenannt", new(0, 0, 900, 900));
        desktop.Open("Editor", "Unbenannt", new(-1920, 0, 900, 900));
        var match = Match(SaveAndReboot());
        Assert.All(match, m => Assert.Equal(MatchKind.Unsure, m.Kind));
        Assert.NotEqual(match[0].Window!.Key, match[1].Window!.Key);
    }

    [Fact]
    public void AChoiceIsFinalAndTheRestFollows()
    {
        desktop.Open("Editor", "Unbenannt", new(0, 0, 900, 900));
        desktop.Open("Editor", "Unbenannt", new(-1920, 0, 900, 900));
        var saved = SaveAndReboot();
        var back = desktop.Read().Windows[1].Key;
        var match = Match(saved, new() { [saved[0].Id] = back });
        Assert.All(match, m => Assert.Equal(MatchKind.Found, m.Kind));
        Assert.Equal(back, match[0].Window!.Key);
        Assert.NotEqual(back, match[1].Window!.Key);
    }

    [Fact]
    public void OneWindowForTwoSavedOnesLeavesOneMissing()
    {
        desktop.Open("Chrome", "A", new(0, 0, 900, 900));
        desktop.Open("Chrome", "B", new(900, 0, 900, 900));
        var saved = SaveAndReboot();
        desktop.Close(desktop.Read().Windows.First(w => w.Title == "B").Key);
        var match = Match(saved);
        Assert.Equal(MatchKind.Found, match.Single(m => m.Saved.Title == "A").Kind);
        Assert.Equal(MatchKind.Missing, match.Single(m => m.Saved.Title == "B").Kind);
    }

    [Fact]
    public void AReusedHandleIsNotTheSameWindow()
    {
        var key = desktop.Open("Chrome", "A", new(0, 0, 900, 900));
        var saved = Arrangement.Capture(desktop.Read());
        Assert.NotEqual(key, key with { ProcessStart = 2 });
        desktop.Close(key);
        desktop.Open("Spotify", "Musik", new(0, 0, 900, 900));
        Assert.Equal(MatchKind.Missing, Assert.Single(Match(saved)).Kind);
    }
}
