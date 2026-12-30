// Harmless windows for the tests. Each argument is "title|x|y|width|height|state|minimum width".
// Everything ends with the standard input.
ApplicationConfiguration.Initialize();
var forms = args.Select(argument =>
{
    var parts = argument.Split('|');
    var bounds = new Rectangle(int.Parse(parts[1]), int.Parse(parts[2]), int.Parse(parts[3]), int.Parse(parts[4]));
    var form = new QuietForm
    {
        Text = parts[0], StartPosition = FormStartPosition.Manual, Bounds = bounds, AutoScaleMode = AutoScaleMode.None, BackColor = Color.FromArgb(40, 42, 60),
        MinimumSize = new(int.Parse(parts[6]), 0), WindowState = Enum.Parse<FormWindowState>(parts[5]),
    };
    form.Show();
    return form;
}).ToList();
Console.Out.WriteLine("ready");
Console.Out.Flush();
_ = Task.Run(() =>
{
    while (Console.In.ReadLine() is { } line)
        if (line.StartsWith("close ")) forms[int.Parse(line[6..])].BeginInvoke(forms[int.Parse(line[6..])].Close);
        else if (line.StartsWith("hang ")) forms[0].BeginInvoke(() => Thread.Sleep(int.Parse(line[5..])));
    Environment.Exit(0);
});
Application.Run();

/// <summary>Doesn't take the keyboard from whoever is working at the PC.</summary>
internal sealed class QuietForm : Form
{
    protected override bool ShowWithoutActivation => true;
}
