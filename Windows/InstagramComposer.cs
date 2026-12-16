using System.Text.RegularExpressions;
using System.Xml;
using System.Xml.Linq;

namespace MirrorMan.Windows;

internal static class InstagramComposer
{
    private const string Package = "com.instagram.android";
    private const string IdPrefix = Package + ":id/";
    private static readonly HashSet<string> SendLabels = new(StringComparer.OrdinalIgnoreCase)
        { "send", "send message", "보내기", "메시지 보내기", "전송", "메시지 전송" };

    private readonly record struct Bounds(int Left, int Top, int Right, int Bottom)
    {
        public int MidX => (Left + Right) / 2;
        public int MidY => (Top + Bottom) / 2;
        public int Height => Bottom - Top;
    }

    internal static (int X, int Y)? SendPoint(string dump)
    {
        var start = dump.IndexOf("<hierarchy", StringComparison.Ordinal);
        var end = dump.LastIndexOf("</hierarchy>", StringComparison.Ordinal);
        if (start < 0 || end < start) return null;
        XDocument document;
        try { document = XDocument.Parse(dump[start..(end + "</hierarchy>".Length)]); }
        catch (XmlException) { return null; }
        var nodes = document.Descendants("node")
            .Where(n => Attr(n, "package") == Package && Attr(n, "enabled") == "true")
            .Select(n => (Node: n, Bounds: ParseBounds(Attr(n, "bounds"))))
            .Where(n => n.Bounds.HasValue).ToArray();

        var composers = nodes.Where(n =>
        {
            var id = Attr(n.Node, "resource-id");
            return Attr(n.Node, "focused") == "true" && (id == IdPrefix + "row_thread_composer_edittext" ||
                (id.StartsWith(IdPrefix, StringComparison.Ordinal) && id.Contains("composer", StringComparison.Ordinal) &&
                Attr(n.Node, "class") == "android.widget.EditText"));
        }).Select(n => n.Bounds!.Value).Distinct().Take(2).ToArray();
        if (composers.Length != 1) return null;

        var composer = composers[0];
        var targets = nodes.Where(n =>
        {
            var id = Attr(n.Node, "resource-id");
            var explicitId = id.StartsWith(IdPrefix, StringComparison.Ordinal) && id.Contains("composer") && id.Contains("send");
            return Attr(n.Node, "clickable") == "true" &&
                (explicitId || SendLabels.Contains(Attr(n.Node, "content-desc")) || SendLabels.Contains(Attr(n.Node, "text")));
        }).Select(n => n.Bounds!.Value).Distinct().Where(bounds =>
            bounds.MidX > composer.MidX && Math.Abs(bounds.MidY - composer.MidY) <=
                Math.Max(32, (bounds.Height + composer.Height) / 2)).Take(2).ToArray();
        return targets.Length == 1 ? (targets[0].MidX, targets[0].MidY) : null;
    }

    private static string Attr(XElement node, string name) => ((string?)node.Attribute(name) ?? "").Trim();

    private static Bounds? ParseBounds(string input)
    {
        var match = Regex.Match(input, @"^\[([0-9]{1,5}),([0-9]{1,5})\]\[([0-9]{1,5}),([0-9]{1,5})\]$");
        if (!match.Success) return null;
        var values = match.Groups.Values.Skip(1).Select(group => int.Parse(group.Value)).ToArray();
        return values[2] > values[0] && values[3] > values[1] && values[2] < 20_000 && values[3] < 20_000
            ? new(values[0], values[1], values[2], values[3]) : null;
    }
}
