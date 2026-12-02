namespace Defrost.Core.Models;

public enum S3StorageClass
{
    Standard,
    StandardIa,
    OneZoneIa,
    IntelligentTiering,
    GlacierIr,
    Glacier,
    DeepArchive,
    ReducedRedundancy,
    Unknown
}

public static class S3StorageClassExtensions
{
    public static S3StorageClass ParseStorageClass(string? code)
    {
        if (string.IsNullOrWhiteSpace(code))
        {
            return S3StorageClass.Standard;
        }

        return code.Trim().ToUpperInvariant() switch
        {
            "STANDARD" => S3StorageClass.Standard,
            "STANDARD_IA" => S3StorageClass.StandardIa,
            "ONEZONE_IA" => S3StorageClass.OneZoneIa,
            "INTELLIGENT_TIERING" => S3StorageClass.IntelligentTiering,
            "GLACIER_IR" => S3StorageClass.GlacierIr,
            "GLACIER" => S3StorageClass.Glacier,
            "DEEP_ARCHIVE" => S3StorageClass.DeepArchive,
            "REDUCED_REDUNDANCY" => S3StorageClass.ReducedRedundancy,
            _ => S3StorageClass.Unknown
        };
    }

    public static string ToAwsCode(this S3StorageClass storageClass) => storageClass switch
    {
        S3StorageClass.Standard => "STANDARD",
        S3StorageClass.StandardIa => "STANDARD_IA",
        S3StorageClass.OneZoneIa => "ONEZONE_IA",
        S3StorageClass.IntelligentTiering => "INTELLIGENT_TIERING",
        S3StorageClass.GlacierIr => "GLACIER_IR",
        S3StorageClass.Glacier => "GLACIER",
        S3StorageClass.DeepArchive => "DEEP_ARCHIVE",
        S3StorageClass.ReducedRedundancy => "REDUCED_REDUNDANCY",
        _ => "UNKNOWN"
    };

    /// <summary>
    /// Objects in GLACIER (Flexible Retrieval) and DEEP_ARCHIVE require RestoreObject before GetObject.
    /// Objects in GLACIER_IR (Instant Retrieval) are immediately readable and do NOT require restore.
    /// </summary>
    public static bool RequiresRestore(this S3StorageClass storageClass) =>
        storageClass is S3StorageClass.Glacier or S3StorageClass.DeepArchive;
}
