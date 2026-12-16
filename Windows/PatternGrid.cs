using System.Globalization;
using System.Text.RegularExpressions;

namespace MirrorMan.Windows;

internal readonly record struct PatternGrid(double X, double Y, double StepX, double StepY)
{
    public static PatternGrid Fallback => new(.50, .60, .27, 0);
    public static PatternGrid For(AndroidDevice phone) => phone.Name == "Galaxy Z Flip7"
        ? new(539.5 / 1080, 1859.5 / 2520, 223.0 / 1080, 223.0 / 2520) : Fallback;

    public PatternGrid Adjusted(double? center, double? gap)
    {
        var x = gap is >= .05 and <= .40 ? gap.Value : StepX;
        var y = center is >= .10 and <= .90 ? center.Value : Y;
        return new(X, y, x, StepY * x / StepX);
    }

    public static PatternGrid? Parse(string output)
    {
        var values = Regex.Matches(output, @"\d+").Select(x => double.Parse(x.Value, CultureInfo.InvariantCulture)).ToArray();
        if (values.Length != 8 || values.Any(x => !double.IsFinite(x))) return null;
        var width = values[2] - values[0];
        var height = values[3] - values[1];
        if (width <= 0 || height <= width || values[4] < values[0] || values[5] < values[1] ||
            values[6] > values[2] || values[7] > values[3]) return null;
        var stepX = (values[6] - values[4]) / (3 * width);
        var stepY = (values[7] - values[5]) / (3 * height);
        return stepX is >= .05 and <= .40 && stepY is >= .02 and <= .30
            ? new(((values[4] + values[6]) / 2 - values[0]) / width, ((values[5] + values[7]) / 2 - values[1]) / height, stepX, stepY) : null;
    }
}
