using System.Collections;
using System.Reflection;
using System.Security.Cryptography;
using CUE4Parse.FileProvider;
using CUE4Parse.MappingsProvider.Usmap;
using CUE4Parse.UE4.Assets;
using CUE4Parse.UE4.Assets.Exports;
using CUE4Parse.UE4.Versions;
using Newtonsoft.Json;
using Newtonsoft.Json.Linq;

return Run(args);

static int Run(string[] args)
{
    if (args.Length == 0 || args[0] is "help" or "--help" or "-h")
    {
        PrintUsage();
        return 0;
    }

    try
    {
        var command = args[0].ToLowerInvariant();
        var options = ParseOptions(args.Skip(1).ToArray());
        var profileName = Require(options, "profile");
        var profile = LoadProfile(profileName, options.GetValueOrDefault("config"));
        using var reader = new GameReader(profile);

        return command switch
        {
            "doctor" => Doctor(reader),
            "list" => ListPackages(reader, options),
            "inventory" => Inventory(reader, options),
            "inspect" => Inspect(reader, options),
            "export" => Export(reader, options),
            "references" => References(reader, options),
            "texture" => Texture(reader, options),
            _ => throw new ArgumentException($"Unknown command: {command}")
        };
    }
    catch (Exception exception)
    {
        Console.Error.WriteLine($"error: {exception.GetBaseException().Message}");
        return 2;
    }
}

static void PrintUsage()
{
    Console.WriteLine("Aphidex Game Reader POC (read-only)");
    Console.WriteLine("  doctor --profile g1|g2");
    Console.WriteLine("  list --profile g1|g2 [--contains text] [--limit 25]");
    Console.WriteLine("  inventory --profile g1|g2 --out scratch/assets.txt");
    Console.WriteLine("  inspect --profile g1|g2 --asset package/path [--object ExportName]");
    Console.WriteLine("  inspect supports --field PropertyName for one property value.");
    Console.WriteLine("  export --profile g1|g2 --asset package/path [--object ExportName] --out scratch/file.json");
    Console.WriteLine("  references --profile g1|g2 --asset package/path");
    Console.WriteLine("  texture --profile g1|g2 --asset package/path [--object TextureExport]");
    Console.WriteLine("Paths and mappings are read from ignored docs/extractor-v2/device.local.json.");
}

static Dictionary<string, string> ParseOptions(string[] args)
{
    var result = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
    for (var i = 0; i < args.Length; i++)
    {
        if (!args[i].StartsWith("--", StringComparison.Ordinal))
            throw new ArgumentException($"Expected an option, got '{args[i]}'.");
        var key = args[i][2..];
        if (i + 1 >= args.Length || args[i + 1].StartsWith("--", StringComparison.Ordinal))
            result[key] = "true";
        else
            result[key] = args[++i];
    }
    return result;
}

static string Require(Dictionary<string, string> options, string key) =>
    options.TryGetValue(key, out var value) && !string.IsNullOrWhiteSpace(value)
        ? value
        : throw new ArgumentException($"Missing required option --{key}.");

static ReaderProfile LoadProfile(string name, string? configuredPath)
{
    var repoRoot = FindRepoRoot();
    var configPath = configuredPath is null
        ? Path.Combine(repoRoot, "docs", "extractor-v2", "device.local.json")
        : Path.GetFullPath(configuredPath);
    if (!File.Exists(configPath))
        throw new FileNotFoundException("Local device configuration not found.");

    var config = JObject.Parse(File.ReadAllText(configPath));
    var definition = config["readerProfiles"]?[name]
        ?? throw new ArgumentException($"No local reader profile named '{name}'.");
    var paths = config["paths"] as JObject ?? throw new InvalidDataException("Local paths are unavailable.");
    var installKey = (string?)definition["installationPathKey"]
        ?? throw new InvalidDataException("Reader profile has no installationPathKey.");
    var installRoot = (string?)paths[installKey]
        ?? throw new InvalidDataException($"Local installation path '{installKey}' is not configured.");
    var archiveRelative = (string?)definition["archiveRelativePath"]
        ?? throw new InvalidDataException("Reader profile has no archiveRelativePath.");
    var mappingPath = (string?)definition["mappingPath"]
        ?? throw new InvalidDataException("Reader profile has no mappingPath.");
    var engineName = (string?)definition["engine"]
        ?? throw new InvalidDataException("Reader profile has no engine.");
    var scratchRoot = (string?)definition["scratchRoot"]
        ?? throw new InvalidDataException("Reader profile has no scratchRoot.");
    if (!Enum.TryParse<EGame>(engineName, out var engine))
        throw new InvalidDataException("Reader profile engine is not supported by this CUE4Parse build.");

    var archiveRoot = Path.GetFullPath(Path.Combine(installRoot, archiveRelative));
    if (!Directory.Exists(archiveRoot) || !File.Exists(mappingPath))
        throw new DirectoryNotFoundException("Configured package directory or mapping is unavailable.");

    return new ReaderProfile(name, installRoot, archiveRoot, mappingPath, Path.GetFullPath(scratchRoot), engine);
}

static string FindRepoRoot()
{
    for (var current = new DirectoryInfo(Environment.CurrentDirectory); current is not null; current = current.Parent)
    {
        if (File.Exists(Path.Combine(current.FullName, "docs", "extractor-v2", "README.md")))
            return current.FullName;
    }
    throw new DirectoryNotFoundException("Run this command from inside the Aphidex repository.");
}

static int Doctor(GameReader reader)
{
    reader.Initialize();
    var typeMappings = reader.Provider.MappingsForGame;
    Console.WriteLine(JsonConvert.SerializeObject(new
    {
        status = reader.Provider.RequiredKeys.Count == 0 ? "ready" : "keys_required",
        profile = reader.Profile.Name,
        project = reader.Provider.ProjectName,
        engineProfile = reader.Profile.Engine.ToString(),
        mountedContainers = reader.MountedContainers,
        indexedPackages = reader.Provider.Files.Count,
        requiredKeyCount = reader.Provider.RequiredKeys.Count,
        mappingParsed = typeMappings is not null,
        mappingType = typeMappings?.GetType().Name
    }, Formatting.Indented));
    return reader.Provider.RequiredKeys.Count == 0 ? 0 : 3;
}

static int ListPackages(GameReader reader, Dictionary<string, string> options)
{
    reader.Initialize();
    var contains = options.GetValueOrDefault("contains", string.Empty);
    var limit = ParsePositiveInt(options.GetValueOrDefault("limit"), 25, 250);
    var matches = reader.Provider.Files.Keys
        .Where(path => string.IsNullOrEmpty(contains) || path.Contains(contains, StringComparison.OrdinalIgnoreCase))
        .OrderBy(path => path, StringComparer.OrdinalIgnoreCase)
        .Take(limit)
        .ToArray();
    foreach (var path in matches)
        Console.WriteLine(path);
    Console.WriteLine($"listed={matches.Length} indexed={reader.Provider.Files.Count}");
    return 0;
}

static int Inventory(GameReader reader, Dictionary<string, string> options)
{
    reader.Initialize();
    var outputPath = Path.GetFullPath(Path.Combine(reader.Profile.ScratchRoot, Require(options, "out")));
    var relativeOutput = Path.GetRelativePath(reader.Profile.ScratchRoot, outputPath);
    if (relativeOutput == "." || relativeOutput == ".." || relativeOutput.StartsWith(".." + Path.DirectorySeparatorChar, StringComparison.Ordinal) || Path.IsPathRooted(relativeOutput))
        throw new InvalidDataException("Inventory output must remain inside the configured scratch directory.");
    Directory.CreateDirectory(Path.GetDirectoryName(outputPath)!);

    var assetPaths = reader.Provider.Files.Keys
        .Where(path => path.EndsWith(".uasset", StringComparison.OrdinalIgnoreCase) || path.EndsWith(".umap", StringComparison.OrdinalIgnoreCase))
        .OrderBy(path => path, StringComparer.OrdinalIgnoreCase)
        .ToArray();
    using (var stream = new FileStream(outputPath, FileMode.CreateNew, FileAccess.Write, FileShare.None))
    using (var writer = new StreamWriter(stream, new System.Text.UTF8Encoding(false)))
    {
        foreach (var path in assetPaths)
            writer.WriteLine(path);
    }
    var bytes = new FileInfo(outputPath).Length;
    using var input = File.OpenRead(outputPath);
    var hash = Convert.ToHexString(SHA256.HashData(input)).ToLowerInvariant();
    Console.WriteLine(JsonConvert.SerializeObject(new { indexedAssets = assetPaths.Length, bytes, sha256 = hash }, Formatting.None));
    return 0;
}

static int Inspect(GameReader reader, Dictionary<string, string> options)
{
    var exports = LoadExports(reader, Require(options, "asset"));
    var selected = SelectExports(exports, options.GetValueOrDefault("object"));
    var summaries = selected.Select(export =>
    {
        var json = JObject.Parse(JsonConvert.SerializeObject(export, Formatting.None));
        var props = json["Properties"] as JObject;
        var requestedField = options.TryGetValue("field", out var field)
            ? props?[field] ?? throw new KeyNotFoundException($"Property '{field}' is absent from export '{export.Name}'.")
            : null;
        return new
        {
            name = export.Name,
            type = export.ExportType,
            classPath = json["Class"]?.ToString(Formatting.None),
            superPath = (json["Super"] ?? json["SuperStruct"])?.ToString(Formatting.None),
            propertyCount = props?.Properties().Count() ?? 0,
            properties = props?.Properties().Select(property => property.Name).ToArray() ?? [],
            requestedField
        };
    });
    Console.WriteLine(JsonConvert.SerializeObject(summaries, Formatting.Indented));
    return 0;
}

static int Export(GameReader reader, Dictionary<string, string> options)
{
    var exports = SelectExports(LoadExports(reader, Require(options, "asset")), options.GetValueOrDefault("object"));
    var outputPath = Path.GetFullPath(Path.Combine(reader.Profile.ScratchRoot, Require(options, "out")));
    var relativeOutput = Path.GetRelativePath(reader.Profile.ScratchRoot, outputPath);
    if (relativeOutput == "." || relativeOutput == ".." || relativeOutput.StartsWith(".." + Path.DirectorySeparatorChar, StringComparison.Ordinal) || Path.IsPathRooted(relativeOutput))
        throw new InvalidDataException("Export output must remain inside the configured scratch directory.");
    Directory.CreateDirectory(Path.GetDirectoryName(outputPath)!);
    var json = JsonConvert.SerializeObject(exports, Formatting.Indented);
    using (var stream = new FileStream(outputPath, FileMode.CreateNew, FileAccess.Write, FileShare.None))
    using (var writer = new StreamWriter(stream))
        writer.Write(json);
    var hash = Convert.ToHexString(SHA256.HashData(File.ReadAllBytes(outputPath))).ToLowerInvariant();
    Console.WriteLine($"exported bytes={new FileInfo(outputPath).Length} sha256={hash}");
    return 0;
}

static int References(GameReader reader, Dictionary<string, string> options)
{
    var packagePath = NormalizeAssetPath(Require(options, "asset"));
    reader.Initialize();
    var package = reader.Provider.LoadPackage(packagePath);
    var imports = package.GetType().GetProperty("ImportMap")?.GetValue(package) as IEnumerable;
    var importRows = imports?.Cast<object>().Select(item => new
    {
        name = ReadMember(item, "ObjectName"),
        className = ReadMember(item, "ClassName"),
        classPackage = ReadMember(item, "ClassPackage"),
        outerIndex = ReadMember(item, "OuterIndex")?.ToString()
    }).ToArray() ?? [];
    var referenceLimit = ParsePositiveInt(options.GetValueOrDefault("limit"), 50, 250);
    var exportRows = package.GetExports().Select(export =>
    {
        var paths = ReadSerializedReferences(export);
        return new
        {
            name = export.Name,
            type = export.ExportType,
            totalPropertyReferencePaths = paths.Length,
            propertyReferencePaths = paths.Take(referenceLimit).ToArray()
        };
    });
    Console.WriteLine(JsonConvert.SerializeObject(new
    {
        package = package.Name,
        directPackageImportCount = importRows.Length,
        directPackageImports = importRows.Take(referenceLimit),
        propertyReferencesAreUnclassifiedPaths = true,
        exports = exportRows
    }, Formatting.Indented));
    return 0;
}

static int Texture(GameReader reader, Dictionary<string, string> options)
{
    var exports = LoadExports(reader, Require(options, "asset"));
    var selected = SelectExports(exports, options.GetValueOrDefault("object"));
    var texture = selected.FirstOrDefault(export => export.ExportType.Contains("Texture", StringComparison.OrdinalIgnoreCase));
    if (texture is null)
        throw new InvalidDataException("Selected package has no texture export.");
    Console.Error.WriteLine($"texture export identified: {texture.Name} ({texture.ExportType}); no image written.");
    Console.Error.WriteLine("CUE4Parse-Conversion is not enabled: its pinned ImageSharp dependency has active security advisories.");
    return 4;
}

static string[] ReadSerializedReferences(UObject export)
{
    var json = JObject.Parse(JsonConvert.SerializeObject(export, Formatting.None));
    var result = new HashSet<string>(StringComparer.Ordinal);
    Walk(json["Properties"], result);
    return result.OrderBy(value => value, StringComparer.Ordinal).ToArray();
}

static void Walk(JToken? token, ISet<string> result)
{
    switch (token)
    {
        case JObject obj:
            foreach (var property in obj.Properties())
                Walk(property.Value, result);
            break;
        case JArray array:
            foreach (var item in array)
                Walk(item, result);
            break;
        case JValue { Type: JTokenType.String } value:
            var text = (string?)value;
            if (text?.StartsWith("/Game/", StringComparison.OrdinalIgnoreCase) == true)
                result.Add(text);
            break;
    }
}

static object? ReadMember(object instance, string name)
{
    var type = instance.GetType();
    return type.GetProperty(name, BindingFlags.Public | BindingFlags.Instance)?.GetValue(instance)
        ?? type.GetField(name, BindingFlags.Public | BindingFlags.Instance)?.GetValue(instance);
}

static UObject[] LoadExports(GameReader reader, string assetPath)
{
    reader.Initialize();
    return reader.Provider.LoadPackage(NormalizeAssetPath(assetPath)).GetExports().ToArray();
}

static UObject[] SelectExports(UObject[] exports, string? name)
{
    if (string.IsNullOrWhiteSpace(name))
        return exports;
    var selected = exports.Where(export => string.Equals(export.Name, name, StringComparison.OrdinalIgnoreCase)).ToArray();
    return selected.Length > 0 ? selected : throw new KeyNotFoundException($"Export '{name}' is absent from the selected package.");
}

static string NormalizeAssetPath(string assetPath)
{
    var normalized = assetPath.Replace('\\', '/').Trim();
    if (normalized.EndsWith(".uasset", StringComparison.OrdinalIgnoreCase))
        normalized = normalized[..^7];
    return normalized.StartsWith("/Game/", StringComparison.OrdinalIgnoreCase)
        ? normalized
        : "/Game/" + normalized.TrimStart('/');
}

static int ParsePositiveInt(string? value, int fallback, int maximum)
{
    if (!int.TryParse(value, out var parsed))
        return fallback;
    if (parsed < 1 || parsed > maximum)
        throw new ArgumentOutOfRangeException(nameof(value), $"Value must be between 1 and {maximum}.");
    return parsed;
}

sealed record ReaderProfile(string Name, string InstallRoot, string ArchiveRoot, string MappingPath, string ScratchRoot, EGame Engine);

sealed class GameReader : IDisposable
{
    public ReaderProfile Profile { get; }
    public DefaultFileProvider Provider { get; }
    public int MountedContainers { get; private set; }
    private bool _initialized;

    public GameReader(ReaderProfile profile)
    {
        Profile = profile;
        Provider = new DefaultFileProvider(
            new DirectoryInfo(profile.ArchiveRoot),
            SearchOption.TopDirectoryOnly,
            new VersionContainer(profile.Engine),
            StringComparer.OrdinalIgnoreCase);
        Provider.MappingsContainer = new FileUsmapTypeMappingsProvider(profile.MappingPath, StringComparer.OrdinalIgnoreCase);
    }

    public void Initialize()
    {
        if (_initialized)
            return;
        Provider.Initialize();
        MountedContainers = Provider.Mount();
        _ = Provider.MappingsForGame;
        _initialized = true;
    }

    public void Dispose() => Provider.Dispose();
}
