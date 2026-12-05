using System.Collections;
using System.Globalization;
using System.Reflection;
using System.Security.Cryptography;
using System.Text.RegularExpressions;
using CUE4Parse.FileProvider;
using CUE4Parse.FileProvider.Objects;
using CUE4Parse.MappingsProvider.Usmap;
using CUE4Parse.UE4.Assets;
using CUE4Parse.UE4.Assets.Exports;
using CUE4Parse.UE4.Assets.Exports.Texture;
using CUE4Parse.UE4.Localization;
using CUE4Parse.UE4.Versions;
using Newtonsoft.Json;
using Newtonsoft.Json.Linq;
using CUE4Parse_Conversion.Options;
using CUE4Parse_Conversion.Textures;
using StbImageWriteSharp;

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
            "localization" => Localization(reader, options),
            "list" => ListPackages(reader, options),
            "inventory" => Inventory(reader, options),
            "inspect" => Inspect(reader, options),
            "export" => Export(reader, options),
            "export-batch" => ExportBatch(reader, options),
            "references" => References(reader, options),
            "graph-scan" => GraphScan(reader, options),
            "texture" => Texture(reader, options),
            "texture-batch" => TextureBatch(reader, options),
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
    Console.WriteLine("  localization --profile g1|g2 --action cultures [--out scratch/file.json]");
    Console.WriteLine("  localization --profile g1|g2 --action resolve --requests-file scratch/requests.json --locales en,es");
    Console.WriteLine("  list --profile g1|g2 [--contains text] [--limit 25]");
    Console.WriteLine("  inventory --profile g1|g2 --out scratch/assets.txt");
    Console.WriteLine("  inspect --profile g1|g2 --asset package/path [--object ExportName]");
    Console.WriteLine("  inspect supports --field PropertyName for one property value.");
    Console.WriteLine("  export --profile g1|g2 --asset package/path [--object ExportName] --out scratch/file.json");
    Console.WriteLine("  export-batch --profile g1|g2 --assets-file scratch/packages.txt --out-dir scratch/content [--limit 250]");
    Console.WriteLine("  references --profile g1|g2 --asset package/path");
    Console.WriteLine("  graph-scan --profile g1|g2 --asset package/path [--depth 2] [--limit 100]");
    Console.WriteLine("  texture --profile g1|g2 --asset package/path [--object TextureExport] --out scratch/file.png");
    Console.WriteLine("  texture-batch --profile g1|g2 --requests-file scratch/requests.json");
    Console.WriteLine("Paths and mappings are read from ignored docs/extractor-v2/device.local.json.");
}

static int Localization(GameReader reader, Dictionary<string, string> options)
{
    reader.Initialize();
    return Require(options, "action").ToLowerInvariant() switch
    {
        "cultures" => LocalizationCultures(reader, options),
        "resolve" => LocalizationResolve(reader, options),
        _ => throw new ArgumentException("Localization action must be cultures or resolve.")
    };
}

static int LocalizationCultures(GameReader reader, Dictionary<string, string> options)
{
    var files = reader.Provider.Files.Values
        .Where(file => Path.GetExtension(file.Path).Equals(".locres", StringComparison.OrdinalIgnoreCase)
            || Path.GetExtension(file.Path).Equals(".locmeta", StringComparison.OrdinalIgnoreCase))
        .Select(file => new
        {
            file,
            extension = Path.GetExtension(file.Path).ToLowerInvariant(),
            culture = LocalizationCultureFromPath(file.Path),
            gameResource = file.Path.StartsWith(reader.Provider.ProjectName + "/", StringComparison.OrdinalIgnoreCase)
        })
        .ToArray();
    var gameMetadata = files.Where(item => item.extension == ".locmeta" && item.gameResource).Select(item => item.file).ToArray();
    RegisterLocalizationCultures(reader, gameMetadata);
    var compiledCultures = gameMetadata.Select(file =>
    {
        using var archive = file.CreateReader();
        return new FTextLocalizationMetaDataResource(archive).CompiledCultures ?? [];
    }).SelectMany(values => values).Distinct(StringComparer.OrdinalIgnoreCase).ToHashSet(StringComparer.OrdinalIgnoreCase);
    var gameLocresEntries = files.Where(item => item.extension == ".locres" && item.gameResource).ToDictionary(item => item.file.Path, item =>
    {
        using var archive = item.file.CreateReader();
        return new FTextLocalizationResource(archive).Entries.Sum(ns => ns.Value.Count);
    }, StringComparer.OrdinalIgnoreCase);
    var cultures = files.Where(item => item.extension == ".locres" && item.gameResource && item.culture is not null)
        .GroupBy(item => item.culture!, StringComparer.OrdinalIgnoreCase)
        .OrderBy(group => group.Key, StringComparer.OrdinalIgnoreCase)
        .Select(group =>
        {
            string? loadError = null;
            var loaded = false;
            try
            {
                reader.Provider.ChangeCulture(group.Key);
                loaded = true;
            }
            catch (Exception exception)
            {
                loadError = exception.GetBaseException().GetType().Name + ": " + exception.GetBaseException().Message;
            }
            return new
            {
                culture = group.Key,
                locresFiles = group.Count(),
                locmetaFiles = compiledCultures.Contains(group.Key) ? gameMetadata.Length : 0,
                loaded,
                entriesLoaded = loaded ? reader.Provider.Internationalization.Count : 0,
                gameEntries = group.Sum(item => gameLocresEntries[item.file.Path]),
                loadError
            };
        })
        .ToArray();

    var resources = files.Select(item =>
    {
        string? metadataJson = null;
        if (item.extension == ".locmeta")
        {
            using var archive = item.file.CreateReader();
            var metadata = new FTextLocalizationMetaDataResource(archive);
            metadataJson = JsonConvert.SerializeObject(metadata, Formatting.None);
        }
        var bytes = reader.Provider.SaveAsset(item.file);
        return new
        {
            path = item.file.Path,
            culture = item.culture,
            gameResource = item.gameResource,
            kind = item.extension == ".locres" ? "localized_resource" : "localization_metadata",
            bytes = item.file.Size,
            sha256 = Convert.ToHexString(SHA256.HashData(bytes)).ToLowerInvariant(),
            metadata = metadataJson is null ? null : JObject.Parse(metadataJson)
        };
    }).OrderBy(item => item.path, StringComparer.OrdinalIgnoreCase).ToArray();
    var manifest = new { profile = reader.Profile.Name, cultures, resourceCount = resources.Length, resources };
    if (options.TryGetValue("out", out var relativeOutput))
    {
        var outputPath = ResolveScratchPath(reader.Profile.ScratchRoot, relativeOutput);
        Directory.CreateDirectory(Path.GetDirectoryName(outputPath)!);
        using var stream = new FileStream(outputPath, FileMode.CreateNew, FileAccess.Write, FileShare.None);
        using var writer = new StreamWriter(stream, new System.Text.UTF8Encoding(false));
        writer.Write(JsonConvert.SerializeObject(manifest, Formatting.None));
    }
    Console.WriteLine(JsonConvert.SerializeObject(new
    {
        profile = reader.Profile.Name,
        cultures = cultures.Select(culture => new { culture.culture, culture.locresFiles, culture.locmetaFiles, culture.loaded, culture.entriesLoaded }),
        resourceCount = resources.Length,
        manifestWritten = options.ContainsKey("out")
    }, Formatting.None));
    return 0;
}

static int LocalizationResolve(GameReader reader, Dictionary<string, string> options)
{
    var requestPath = ResolveScratchPath(reader.Profile.ScratchRoot, Require(options, "requests-file"));
    var requests = JArray.Parse(File.ReadAllText(requestPath));
    if (requests.Count > 100000)
        throw new ArgumentOutOfRangeException("requests-file", "A localization batch may contain at most 100000 identities.");

    var resources = reader.Provider.Files.Values
        .Where(file => Path.GetExtension(file.Path).Equals(".locres", StringComparison.OrdinalIgnoreCase)
            && file.Path.StartsWith(reader.Provider.ProjectName + "/", StringComparison.OrdinalIgnoreCase))
        .Select(file => LocalizationCultureFromPath(file.Path))
        .Where(culture => culture is not null)
        .Select(culture => culture!)
        .Distinct(StringComparer.OrdinalIgnoreCase)
        .ToHashSet(StringComparer.OrdinalIgnoreCase);
    RegisterLocalizationCultures(reader, reader.Provider.Files.Values.Where(file =>
        Path.GetExtension(file.Path).Equals(".locmeta", StringComparison.OrdinalIgnoreCase)
        && file.Path.StartsWith(reader.Provider.ProjectName + "/", StringComparison.OrdinalIgnoreCase)));
    var locales = options.TryGetValue("locales", out var localeArgument)
        && !localeArgument.Equals("all", StringComparison.OrdinalIgnoreCase)
        ? localeArgument.Split(',', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries).Distinct(StringComparer.OrdinalIgnoreCase).ToArray()
        : resources.OrderBy(locale => locale, StringComparer.OrdinalIgnoreCase).ToArray();
    if (locales.Length > 30)
        throw new ArgumentOutOfRangeException("locales", "At most 30 cultures may be resolved in one pass.");

    var results = new JArray();
    foreach (var locale in locales)
    {
        var isAvailable = resources.Contains(locale);
        string? loadError = null;
        var loaded = false;
        if (isAvailable)
        {
            try
            {
                reader.Provider.ChangeCulture(locale);
                loaded = true;
            }
            catch (Exception exception)
            {
                loadError = exception.GetBaseException().GetType().Name + ": " + exception.GetBaseException().Message;
            }
        }
        var marker = "__APHIDEX_UNRESOLVED_" + Guid.NewGuid().ToString("N") + "__";
        foreach (var request in requests.OfType<JObject>())
        {
            var ns = request.Value<string>("namespace");
            var key = request.Value<string>("key");
            var source = request.Value<string>("sourceText");
            var identityKind = request.Value<string>("identityKind") ?? "namespace_key";
            var isStringTableReference = identityKind.Equals("string_table_reference", StringComparison.OrdinalIgnoreCase);
            var value = isAvailable && loaded && !isStringTableReference && !string.IsNullOrWhiteSpace(ns) && !string.IsNullOrWhiteSpace(key)
                ? reader.Provider.Internationalization.SafeGet(ns, key, marker)
                : marker;
            var found = !string.Equals(value, marker, StringComparison.Ordinal);
            results.Add(new JObject
            {
                ["requestId"] = request.Value<string>("requestId"),
                ["identityKind"] = identityKind,
                ["namespace"] = ns,
                ["key"] = key,
                ["tableId"] = request.Value<string>("tableId"),
                ["sourceText"] = source,
                ["requestedCulture"] = locale,
                ["resolvedCulture"] = found ? locale : null,
                ["cultureLoadError"] = loadError,
                ["value"] = found ? value : source,
                ["origin"] = isStringTableReference ? null : found ? "locres_namespace_key" : source is null ? null : "source_text_fallback",
                ["status"] = !isAvailable ? "culture_unavailable" : !loaded ? "culture_load_failed" : isStringTableReference ? "string_table_reference_unresolved" : found ? source is not null && string.Equals(source, value, StringComparison.Ordinal) ? "resolved_same_as_source" : "resolved" : source is null ? "unresolved" : "fallback_source"
            });
        }
    }

    if (options.TryGetValue("out", out var relativeOutput))
    {
        var outputPath = ResolveScratchPath(reader.Profile.ScratchRoot, relativeOutput);
        Directory.CreateDirectory(Path.GetDirectoryName(outputPath)!);
        using var stream = new FileStream(outputPath, FileMode.CreateNew, FileAccess.Write, FileShare.None);
        using var writer = new StreamWriter(stream, new System.Text.UTF8Encoding(false));
        writer.Write(results.ToString(Formatting.None));
    }
    var summary = results.OfType<JObject>().GroupBy(row => row.Value<string>("status") ?? "unknown")
        .OrderBy(group => group.Key, StringComparer.Ordinal).ToDictionary(group => group.Key, group => group.Count());
    Console.WriteLine(JsonConvert.SerializeObject(new { profile = reader.Profile.Name, requests = requests.Count, cultures = locales, results = results.Count, status = summary, outputWritten = options.ContainsKey("out") }, Formatting.None));
    return 0;
}

static void RegisterLocalizationCultures(GameReader reader, IEnumerable<GameFile> metadataFiles)
{
    // CUE4Parse validates ChangeCulture against cultures registered from locmeta or INI.
    // These games ship locmeta but no relevant CulturesToStage config in the mounted provider.
    var register = reader.Provider.Internationalization.GetType().GetMethod(
        "InitFromMeta", BindingFlags.Instance | BindingFlags.NonPublic, [typeof(FTextLocalizationMetaDataResource)]);
    if (register is null)
        throw new InvalidOperationException("Installed CUE4Parse does not expose its locmeta culture initializer.");

    foreach (var file in metadataFiles)
    {
        using var archive = file.CreateReader();
        var metadata = new FTextLocalizationMetaDataResource(archive);
        register.Invoke(reader.Provider.Internationalization, [metadata]);
    }
}

static string? LocalizationCultureFromPath(string path)
{
    var parts = path.Replace('\\', '/').Split('/', StringSplitOptions.RemoveEmptyEntries);
    for (var index = 0; index + 1 < parts.Length; index++)
    {
        if (!parts[index].Equals("Localization", StringComparison.OrdinalIgnoreCase)) continue;
        for (var cultureIndex = index + 1; cultureIndex < parts.Length - 1; cultureIndex++)
        {
            if (!Regex.IsMatch(parts[cultureIndex], "^[A-Za-z]{2,3}(?:[-_][A-Za-z0-9]{2,8}){0,2}$", RegexOptions.CultureInvariant))
                continue;
            try
            {
                var culture = CultureInfo.GetCultureInfo(parts[cultureIndex]);
                if (culture.Name.Length is >= 2 and <= 16)
                    return culture.Name;
            }
            catch (CultureNotFoundException) { }
        }
    }
    return null;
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
        var requestedFields = new Dictionary<string, object?>(StringComparer.OrdinalIgnoreCase);
        if (options.TryGetValue("fields", out var requested))
        {
            var fields = requested.Split(',', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries).Distinct(StringComparer.OrdinalIgnoreCase).ToArray();
            if (fields.Length > 20) throw new ArgumentOutOfRangeException("fields", "At most 20 property fields may be requested.");
            foreach (var field in fields)
            {
                var value = props?[field] ?? throw new KeyNotFoundException($"Property '{field}' is absent from export '{export.Name}'.");
                var fieldJson = value.ToString(Formatting.None);
                var bytes = System.Text.Encoding.UTF8.GetByteCount(fieldJson);
                requestedFields[field] = bytes <= 65536 ? value : new { truncated = true, jsonBytes = bytes, semanticSha256 = SemanticHash(value) };
            }
        }
        return new
        {
            name = export.Name,
            type = export.ExportType,
            classPath = json["Class"]?.ToString(Formatting.None),
            superPath = (json["Super"] ?? json["SuperStruct"])?.ToString(Formatting.None),
            propertyCount = props?.Properties().Count() ?? 0,
            properties = props?.Properties().Select(property => property.Name).ToArray() ?? [],
            requestedFields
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

static int ExportBatch(GameReader reader, Dictionary<string, string> options)
{
    var scratchRoot = Path.GetFullPath(reader.Profile.ScratchRoot);
    var inputPath = ResolveScratchPath(scratchRoot, Require(options, "assets-file"));
    var outputRoot = ResolveScratchPath(scratchRoot, Require(options, "out-dir"));
    var limit = ParsePositiveInt(options.GetValueOrDefault("limit"), 100, 250);
    var packages = File.ReadLines(inputPath)
        .Select(line => line.Trim())
        .Where(line => line.Length > 0 && !line.StartsWith('#'))
        .Select(NormalizeAssetPath)
        .Distinct(StringComparer.OrdinalIgnoreCase)
        .Take(limit + 1)
        .ToArray();
    if (packages.Length > limit)
        throw new ArgumentOutOfRangeException("assets-file", $"Batch exceeds the {limit} package limit.");

    reader.Initialize();
    Directory.CreateDirectory(outputRoot);
    var rows = new List<object>();
    long totalBytes = 0;
    const long totalLimit = 256L * 1024 * 1024;
    const int packageLimit = 32 * 1024 * 1024;
    foreach (var packagePath in packages)
    {
        var relative = packagePath["/Game/".Length..];
        if (relative.Split('/').Any(segment => segment is "" or "." or "..") || Path.IsPathRooted(relative))
        {
            rows.Add(new { package = packagePath, status = "failed", error = "invalid_package_path" });
            continue;
        }
        var outputPath = Path.GetFullPath(Path.Combine(outputRoot, "Content", relative + ".json"));
        var relCheck = Path.GetRelativePath(outputRoot, outputPath);
        if (relCheck == ".." || relCheck.StartsWith(".." + Path.DirectorySeparatorChar, StringComparison.Ordinal) || Path.IsPathRooted(relCheck))
        {
            rows.Add(new { package = packagePath, status = "failed", error = "invalid_output_path" });
            continue;
        }
        if (File.Exists(outputPath))
        {
            var cachedBytes = new FileInfo(outputPath).Length;
            if (cachedBytes <= packageLimit && totalBytes + cachedBytes <= totalLimit)
            {
                try
                {
                    _ = JArray.Parse(File.ReadAllText(outputPath));
                    totalBytes += cachedBytes;
                    rows.Add(new { package = packagePath, status = "reused", relativePath = Path.GetRelativePath(outputRoot, outputPath), bytes = cachedBytes });
                }
                catch (JsonException)
                {
                    rows.Add(new { package = packagePath, status = "failed", error = "cached_package_invalid_json" });
                }
                continue;
            }
            rows.Add(new { package = packagePath, status = "failed", error = "cached_package_exceeds_batch_limit" });
            continue;
        }
        try
        {
            var exports = LoadExports(reader, packagePath);
            var json = JsonConvert.SerializeObject(exports, Formatting.Indented);
            var bytes = System.Text.Encoding.UTF8.GetByteCount(json);
            if (bytes > packageLimit || totalBytes + bytes > totalLimit)
            {
                rows.Add(new { package = packagePath, status = "failed", error = "batch_size_limit_exceeded" });
                continue;
            }
            Directory.CreateDirectory(Path.GetDirectoryName(outputPath)!);
            using (var stream = new FileStream(outputPath, FileMode.CreateNew, FileAccess.Write, FileShare.None))
            using (var writer = new StreamWriter(stream, new System.Text.UTF8Encoding(false)))
            {
                writer.Write(json);
                writer.Flush();
                stream.Flush(true);
            }
            totalBytes += bytes;
            rows.Add(new { package = packagePath, status = "exported", relativePath = Path.GetRelativePath(outputRoot, outputPath), bytes, sha256 = Convert.ToHexString(SHA256.HashData(System.Text.Encoding.UTF8.GetBytes(json))).ToLowerInvariant() });
        }
        catch (Exception exception)
        {
            rows.Add(new { package = packagePath, status = "failed", error = exception.GetBaseException().GetType().Name });
        }
    }
    var exported = rows.Count(row => (string?)JObject.FromObject(row)["status"] == "exported");
    var reused = rows.Count(row => (string?)JObject.FromObject(row)["status"] == "reused");
    var failed = rows.Count - exported - reused;
    Console.WriteLine(JsonConvert.SerializeObject(new { profile = reader.Profile.Name, requested = packages.Length, exported, reused, failed, totalBytes, packages = rows }, Formatting.None));
    return failed == 0 ? 0 : 5;
}

static string ResolveScratchPath(string scratchRoot, string relativePath)
{
    if (Path.IsPathRooted(relativePath))
        throw new InvalidDataException("Batch input/output paths must be relative to scratch.");
    var fullPath = Path.GetFullPath(Path.Combine(scratchRoot, relativePath));
    var relative = Path.GetRelativePath(scratchRoot, fullPath);
    if (relative is "." or ".." || relative.StartsWith(".." + Path.DirectorySeparatorChar, StringComparison.Ordinal) || Path.IsPathRooted(relative))
        throw new InvalidDataException("Batch input/output paths must remain inside scratch.");
    return fullPath;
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

static int GraphScan(GameReader reader, Dictionary<string, string> options)
{
    reader.Initialize();
    var depthLimit = ParseBoundedInt(options.GetValueOrDefault("depth"), 1, 0, 5);
    var nodeLimit = ParsePositiveInt(options.GetValueOrDefault("limit"), 50, 250);
    var root = NormalizeAssetPath(Require(options, "asset"));
    var checkpointDirectory = options.GetValueOrDefault("checkpoint-dir");
    var queue = new Queue<(string Path, int Depth)>();
    var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
    var nodes = new List<object>();
    var edges = new List<object>();
    var pending = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
    var checkpoints = new List<(string Path, int Depth, JArray Edges)>();
    var checkpointFilesFound = 0;
    if (!string.IsNullOrWhiteSpace(checkpointDirectory))
    {
        Directory.CreateDirectory(checkpointDirectory);
        foreach (var checkpointPath in Directory.EnumerateFiles(checkpointDirectory, "*.json"))
        {
            checkpointFilesFound++;
            try
            {
                var checkpoint = JObject.Parse(File.ReadAllText(checkpointPath));
                var packagePath = checkpoint["packagePath"]?.ToString();
                var checkpointNodes = checkpoint["nodes"] as JArray;
                var checkpointEdges = checkpoint["edges"] as JArray;
                if (string.IsNullOrWhiteSpace(packagePath) || checkpointNodes is null || checkpointEdges is null || checkpoint["success"]?.Value<bool>() != true)
                {
                    File.Delete(checkpointPath);
                    continue;
                }
                packagePath = NormalizeAssetPath(packagePath);
                if (!seen.Add(packagePath)) continue;
                foreach (var node in checkpointNodes) nodes.Add(node.DeepClone());
                foreach (var edge in checkpointEdges) edges.Add(edge.DeepClone());
                checkpoints.Add((packagePath, checkpoint["depth"]?.Value<int>() ?? 0, checkpointEdges));
            }
            catch (Exception)
            {
                File.Delete(checkpointPath);
            }
        }
    }
    queue.Enqueue((root, 0));
    foreach (var checkpoint in checkpoints)
    {
        if (checkpoint.Depth >= depthLimit) continue;
        foreach (var edge in checkpoint.Edges)
        {
            var target = edge["target"]?.ToString();
            if (!string.IsNullOrWhiteSpace(target)) queue.Enqueue((target, checkpoint.Depth + 1));
        }
    }

    while (queue.Count > 0 && nodes.Count < nodeLimit)
    {
        var (assetPath, depth) = queue.Dequeue();
        assetPath = NormalizeAssetPath(assetPath);
        if (!seen.Add(assetPath)) continue;
        var nodeStart = nodes.Count;
        var edgeStart = edges.Count;
        var failed = false;
        try
        {
            var package = reader.Provider.LoadPackage(assetPath);
            var imports = package.GetType().GetProperty("ImportMap")?.GetValue(package) as IEnumerable;
            if (imports is not null)
            {
                foreach (var import in imports.Cast<object>())
                {
                    var name = ReadMember(import, "ObjectName")?.ToString();
                    var className = ReadMember(import, "ClassName")?.ToString();
                    var classPackage = ReadMember(import, "ClassPackage")?.ToString();
                    edges.Add(new { source = assetPath, sourceObject = (string?)null, field = (string?)null, target = (string?)null, targetObject = name, relation = "package_import", resolution = "unresolved", details = new { className, classPackage } });
                }
            }

            var exports = package.GetExports().ToArray();
            foreach (var export in exports)
            {
                var json = JObject.Parse(JsonConvert.SerializeObject(export, Formatting.None));
                var classPath = json["Class"]?.ToString(Formatting.None);
                var superPath = (json["Super"] ?? json["SuperStruct"])?.ToString(Formatting.None);
                var properties = json["Properties"] as JObject ?? new JObject();
                var propertyRows = properties.Properties().Select(property => new
                {
                    name = property.Name,
                    jsonType = property.Value.Type.ToString(),
                    semanticSha256 = SemanticHash(property.Value)
                }).ToArray();
                var objectPath = assetPath + "." + export.Name;
                var tableRows = ReadDataTableRows(export, properties);
                var semanticObject = new JObject
                {
                    ["className"] = export.ExportType,
                    ["classPath"] = json["Class"]?.DeepClone(),
                    ["superPath"] = (json["Super"] ?? json["SuperStruct"])?.DeepClone(),
                    ["properties"] = properties.DeepClone()
                };
                nodes.Add(new
                {
                    kind = "object", path = objectPath, package = assetPath, name = export.Name,
                    className = export.ExportType, classPath, superPath,
                    semanticSha256 = SemanticHash(semanticObject), properties = propertyRows,
                    rows = tableRows
                });
                if (!string.IsNullOrWhiteSpace(superPath))
                {
                    var parentPath = ParseObjectReference(superPath);
                    var parentPackage = ReferencePackagePath(parentPath);
                    var external = parentPath.StartsWith("/Script/", StringComparison.OrdinalIgnoreCase);
                    edges.Add(new { source = objectPath, sourceObject = export.Name, field = "Super", target = parentPackage, targetObject = parentPath, relation = "class_inheritance", resolution = external ? "external_reference" : parentPackage is null ? "unresolved" : "package_path_candidate", details = (object?)null });
                    if (parentPackage is not null && depth < depthLimit && seen.Count + queue.Count < nodeLimit) queue.Enqueue((parentPackage, depth + 1));
                }

                foreach (var reference in CollectReferencePaths(properties))
                {
                    var targetPackage = ReferencePackagePath(reference.Value);
                    var candidate = targetPackage is not null;
                    edges.Add(new { source = objectPath, sourceObject = export.Name, field = reference.Field, target = candidate ? targetPackage : null, targetObject = reference.Value, relation = "serialized_object_reference_unclassified", resolution = candidate ? "package_path_candidate" : "unresolved", details = (object?)null });
                    if (candidate && depth < depthLimit && seen.Count + queue.Count < nodeLimit && targetPackage is not null)
                        queue.Enqueue((targetPackage, depth + 1));
                    else if (!candidate)
                        pending.Add(reference.Value);
                }
            }
            nodes.Add(new { kind = "package", path = assetPath, package = assetPath, name = Path.GetFileName(assetPath), className = "Package", classPath = (string?)null, superPath = (string?)null, semanticSha256 = SemanticHash(JArray.FromObject(exports.Select(e => JsonConvert.SerializeObject(e, Formatting.None)))), properties = Array.Empty<object>(), rows = Array.Empty<object>() });
        }
        catch (Exception exception)
        {
            failed = true;
            nodes.Add(new { kind = "package", path = assetPath, package = assetPath, name = Path.GetFileName(assetPath), className = "Package", classPath = (string?)null, superPath = (string?)null, semanticSha256 = (string?)null, properties = Array.Empty<object>(), rows = Array.Empty<object>(), error = exception.GetBaseException().GetType().Name });
        }
        if (!string.IsNullOrWhiteSpace(checkpointDirectory))
        {
            var payload = new JObject
            {
                ["packagePath"] = assetPath,
                ["depth"] = depth,
                ["success"] = !failed,
                ["nodes"] = JArray.FromObject(nodes.Skip(nodeStart)),
                ["edges"] = JArray.FromObject(edges.Skip(edgeStart))
            };
            var targetPath = Path.Combine(checkpointDirectory, Convert.ToHexString(SHA256.HashData(System.Text.Encoding.UTF8.GetBytes(assetPath))).ToLowerInvariant() + ".json");
            var temporaryPath = targetPath + ".tmp";
            using (var stream = new FileStream(temporaryPath, FileMode.Create, FileAccess.Write, FileShare.None))
            using (var writer = new StreamWriter(stream, new System.Text.UTF8Encoding(false)))
            {
                writer.Write(payload.ToString(Formatting.None));
                writer.Flush();
                stream.Flush(true);
            }
            File.Move(temporaryPath, targetPath, true);
            if (!OperatingSystem.IsWindows())
                File.SetUnixFileMode(targetPath, UnixFileMode.UserRead | UnixFileMode.UserWrite);
        }
    }
    var emittedEdges = edges.Select(edge =>
    {
        var row = JObject.FromObject(edge);
        var target = row["target"]?.ToString();
        if (row["resolution"]?.ToString() == "package_path_candidate" && target is not null && seen.Contains(target))
            row["resolution"] = "package_loaded_object_unverified";
        return row;
    }).ToArray();
    Console.WriteLine(JsonConvert.SerializeObject(new
    {
        root, maxDepth = depthLimit, nodeLimit, checkpointFilesFound, resumedPackages = checkpoints.Count, nodes, edges = emittedEdges,
        unresolvedCount = emittedEdges.Count(edge => (string?)edge["resolution"] == "unresolved"),
        truncated = queue.Count > 0,
        pendingReferenceCount = pending.Count
    }, Formatting.None));
    return 0;
}

static string SemanticHash(JToken token)
{
    var canonical = Canonicalize(token);
    return Convert.ToHexString(SHA256.HashData(System.Text.Encoding.UTF8.GetBytes(canonical.ToString(Formatting.None)))).ToLowerInvariant();
}

static JToken Canonicalize(JToken token) => token switch
{
    JObject obj => new JObject(obj.Properties().OrderBy(property => property.Name, StringComparer.Ordinal).Select(property => new JProperty(property.Name, Canonicalize(property.Value)))),
    JArray array => new JArray(array.Select(Canonicalize)),
    _ => token.DeepClone()
};

static string CleanObjectPath(string value) => value.Trim('"', '\'');

static string ParseObjectReference(string value)
{
    try
    {
        var parsed = JObject.Parse(value);
        var package = parsed["ObjectPath"]?.ToString();
        var name = parsed["ObjectName"]?.ToString();
        if (!string.IsNullOrWhiteSpace(package) && !string.IsNullOrWhiteSpace(name))
        {
            name = System.Text.RegularExpressions.Regex.Replace(name, "^[^']*'|'$", "");
            return package + "." + name;
        }
    }
    catch (JsonException) { }
    return CleanObjectPath(value);
}

static string? ReferencePackagePath(string value)
{
    var cleaned = CleanObjectPath(value).Replace('\\', '/');
    var dot = cleaned.IndexOf('.', StringComparison.Ordinal);
    if (dot >= 0) cleaned = cleaned[..dot];
    if (!cleaned.StartsWith("/Game/", StringComparison.OrdinalIgnoreCase)) return null;
    return cleaned;
}

static List<(string Field, string Value)> CollectReferencePaths(JToken? root)
{
    var results = new List<(string, string)>();
    void Visit(JToken? token, string path)
    {
        switch (token)
        {
            case JObject obj:
                foreach (var property in obj.Properties()) Visit(property.Value, path.Length == 0 ? property.Name : path + "." + property.Name);
                break;
            case JArray array:
                for (var i = 0; i < array.Count; i++) Visit(array[i], path + "[" + i + "]");
                break;
            case JValue { Type: JTokenType.String } value:
                var text = (string?)value;
                if (text?.StartsWith("/Game/", StringComparison.OrdinalIgnoreCase) == true) results.Add((path, text));
                break;
        }
    }
    Visit(root, string.Empty);
    return results;
}

static object[] ReadDataTableRows(UObject export, JObject properties)
{
    var jsonRows = properties.Properties().FirstOrDefault(property => property.Name.Equals("RowMap", StringComparison.OrdinalIgnoreCase) || property.Name.Equals("Rows", StringComparison.OrdinalIgnoreCase))?.Value;
    if (jsonRows is JObject objectRows)
        return objectRows.Properties().Select(row => (object)new { name = row.Name, semanticSha256 = SemanticHash(row.Value), valueType = "semantic_json" }).ToArray();
    if (export.ExportType.Equals("DataTable", StringComparison.OrdinalIgnoreCase))
    {
        var rowMap = ReadMember(export, "RowMap") ?? ReadMember(export, "TableData");
        if (rowMap is IDictionary dictionary)
        {
            var result = new List<object>();
            foreach (DictionaryEntry entry in dictionary)
            {
                if (entry.Key is null || entry.Value is null) continue;
                if (entry.Value is byte[] bytes)
                    result.Add(new { name = entry.Key.ToString(), semanticSha256 = Convert.ToHexString(SHA256.HashData(bytes)).ToLowerInvariant(), valueType = "serialized_row_bytes" });
                else
                    result.Add(new { name = entry.Key.ToString(), semanticSha256 = SemanticHash(JToken.FromObject(entry.Value)), valueType = "semantic_runtime_object" });
            }
            return result.ToArray();
        }
    }
    return [];
}

static int Texture(GameReader reader, Dictionary<string, string> options)
{
    var exports = LoadExports(reader, Require(options, "asset"));
    var selected = SelectExports(exports, options.GetValueOrDefault("object"));
    var texture = selected.OfType<UTexture2D>().FirstOrDefault();
    if (texture is null)
        throw new InvalidDataException("Selected package has no UTexture2D export.");
    var outputPath = ResolveScratchPath(reader.Profile.ScratchRoot, Require(options, "out"));
    var metadataPath = outputPath + ".json";
    Directory.CreateDirectory(Path.GetDirectoryName(outputPath)!);
    var decoded = texture.Decode(new ExportOptions())
        ?? throw new InvalidDataException("CUE4Parse returned no decoded mip for the selected texture.");
    var rgba = ToRgba(decoded);
    if (decoded.Width <= 0 || decoded.Height <= 0 || rgba.Length != checked(decoded.Width * decoded.Height * 4))
        throw new InvalidDataException("Decoded texture dimensions or pixel buffer length are invalid.");
    var alphaPixels = 0;
    for (var i = 3; i < rgba.Length; i += 4)
        if (rgba[i] != byte.MaxValue) alphaPixels++;
    var writer = new ImageWriter();
    using (var stream = new FileStream(outputPath, FileMode.CreateNew, FileAccess.Write, FileShare.None))
    {
        writer.WritePng(rgba, decoded.Width, decoded.Height, ColorComponents.RedGreenBlueAlpha, stream);
        stream.Flush(true);
    }
    var mips = texture.PlatformData.Mips.Select(mip => new { width = mip.SizeX, height = mip.SizeY, depth = mip.SizeZ }).ToArray();
    var sourceMip = texture.PlatformData.Mips.FirstOrDefault(mip => mip.BulkData?.Data is { Length: > 0 });
    var metadata = new
    {
        schema = "aphidex-texture-export-v1",
        profile = reader.Profile.Name,
        package = Require(options, "asset"),
        objectName = texture.Name,
        exportType = texture.ExportType,
        sourcePixelFormat = texture.Format.ToString(),
        decodedPixelFormat = decoded.PixelFormat.ToString(),
        width = decoded.Width,
        height = decoded.Height,
        mipCount = mips.Length,
        mips,
        alphaPixels,
        alphaPresent = alphaPixels > 0,
        sourceMipSha256 = sourceMip?.BulkData?.Data is { Length: > 0 } mipBytes
            ? Convert.ToHexString(SHA256.HashData(mipBytes)).ToLowerInvariant() : null,
        decodedRgbaSha256 = Convert.ToHexString(SHA256.HashData(rgba)).ToLowerInvariant(),
        pngSha256 = Convert.ToHexString(SHA256.HashData(File.ReadAllBytes(outputPath))).ToLowerInvariant(),
        decoder = "CUE4Parse-Conversion 1.2.2.202612",
        encoder = "StbImageWriteSharp 1.16.7",
        texturePlatform = "DesktopMobile"
    };
    using (var stream = new FileStream(metadataPath, FileMode.CreateNew, FileAccess.Write, FileShare.None))
    using (var textWriter = new StreamWriter(stream, new System.Text.UTF8Encoding(false)))
        textWriter.Write(JsonConvert.SerializeObject(metadata, Formatting.None));
    Console.WriteLine(JsonConvert.SerializeObject(metadata, Formatting.None));
    return 0;
}

static int TextureBatch(GameReader reader, Dictionary<string, string> options)
{
    var requestPath = ResolveScratchPath(reader.Profile.ScratchRoot, Require(options, "requests-file"));
    var requests = JArray.Parse(File.ReadAllText(requestPath));
    var stdout = Console.Out;
    var succeeded = 0;
    foreach (var request in requests.OfType<JObject>())
    {
        var asset = (string?)request["asset"] ?? "";
        var output = (string?)request["out"] ?? "";
        var textureOptions = new Dictionary<string, string>(options, StringComparer.OrdinalIgnoreCase)
        {
            ["asset"] = asset,
            ["out"] = output
        };
        if ((string?)request["object"] is { Length: > 0 } objectName)
            textureOptions["object"] = objectName;
        else
            textureOptions.Remove("object");
        using var capture = new StringWriter(CultureInfo.InvariantCulture);
        try
        {
            Console.SetOut(capture);
            Texture(reader, textureOptions);
            Console.SetOut(stdout);
            var result = JObject.Parse(capture.ToString().Trim());
            Console.WriteLine(JsonConvert.SerializeObject(new { status = "ok", asset, output, result }, Formatting.None));
            succeeded++;
        }
        catch (Exception exception)
        {
            Console.SetOut(stdout);
            Console.WriteLine(JsonConvert.SerializeObject(new
            {
                status = "error", asset, output,
                errorType = exception.GetBaseException().GetType().Name,
                error = exception.GetBaseException().Message
            }, Formatting.None));
        }
        finally
        {
            Console.SetOut(stdout);
        }
    }
    Console.Error.WriteLine($"texture-batch: {succeeded}/{requests.Count} decoded");
    return 0;
}

static byte[] ToRgba(CTexture texture)
{
    if (texture.PixelFormat == EPixelFormat.PF_R8G8B8A8)
    {
        if (texture.Data.Length != checked(texture.Width * texture.Height * 4))
            throw new InvalidDataException("RGBA texture byte count does not match dimensions.");
        return texture.Data;
    }
    if (texture.PixelFormat == EPixelFormat.PF_B8G8R8A8)
    {
        if (texture.Data.Length != checked(texture.Width * texture.Height * 4))
            throw new InvalidDataException("BGRA texture byte count does not match dimensions.");
        var result = texture.Data.ToArray();
        for (var i = 0; i < result.Length; i += 4)
            (result[i], result[i + 2]) = (result[i + 2], result[i]);
        return result;
    }
    if (texture.PixelFormat == EPixelFormat.PF_R8G8B8)
    {
        var pixels = checked(texture.Width * texture.Height);
        if (texture.Data.Length != checked(pixels * 3))
            throw new InvalidDataException("RGB texture byte count does not match dimensions.");
        var result = new byte[checked(pixels * 4)];
        for (int src = 0, dst = 0; src < texture.Data.Length; src += 3, dst += 4)
        {
            result[dst] = texture.Data[src];
            result[dst + 1] = texture.Data[src + 1];
            result[dst + 2] = texture.Data[src + 2];
            result[dst + 3] = byte.MaxValue;
        }
        return result;
    }
    if (texture.PixelFormat == EPixelFormat.PF_G8)
    {
        var pixels = checked(texture.Width * texture.Height);
        if (texture.Data.Length != pixels)
            throw new InvalidDataException("Grayscale texture byte count does not match dimensions.");
        var result = new byte[checked(pixels * 4)];
        for (int src = 0, dst = 0; src < pixels; src++, dst += 4)
        {
            result[dst] = result[dst + 1] = result[dst + 2] = texture.Data[src];
            result[dst + 3] = byte.MaxValue;
        }
        return result;
    }
    throw new NotSupportedException($"PNG RGBA normalization does not support decoded format {texture.PixelFormat}.");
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

static int ParseBoundedInt(string? value, int fallback, int minimum, int maximum)
{
    if (!int.TryParse(value, out var parsed))
        return fallback;
    if (parsed < minimum || parsed > maximum)
        throw new ArgumentOutOfRangeException(nameof(value), $"Value must be between {minimum} and {maximum}.");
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
