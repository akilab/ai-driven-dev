using System.Globalization;

if (args.Length != 5 || args[0] != "search" ||
    !DateOnly.TryParseExact(args[2], "yyyy-MM-dd", CultureInfo.InvariantCulture,
        DateTimeStyles.None, out var from) ||
    !DateOnly.TryParseExact(args[3], "yyyy-MM-dd", CultureInfo.InvariantCulture,
        DateTimeStyles.None, out var to) || from > to)
{
    Console.Error.WriteLine("Usage: search <log.tsv> <from yyyy-MM-dd> <to yyyy-MM-dd> <keyword>");
    return 2;
}

try
{
    foreach (var line in File.ReadLines(args[1]))
    {
        var fields = line.Split('\t');
        if (fields.Length != 3 ||
            !DateOnly.TryParseExact(fields[0], "yyyy-MM-dd", CultureInfo.InvariantCulture,
                DateTimeStyles.None, out var date))
        {
            continue;
        }

        if (date >= from && date <= to &&
            fields[2].Contains(args[4], StringComparison.OrdinalIgnoreCase))
        {
            Console.WriteLine(line);
        }
    }
}
catch (IOException)
{
    Console.Error.WriteLine("Could not read the log file.");
    return 1;
}
catch (UnauthorizedAccessException)
{
    Console.Error.WriteLine("Could not read the log file.");
    return 1;
}

return 0;
