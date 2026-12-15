using System.Text.Json.Serialization;

namespace GZCTF.Utils;

internal static class ChallengePorts
{
    internal const int MaximumCount = 16;

    internal static bool Valid(int? primary, int[]? additional)
    {
        if (primary is not (>= 1 and <= 65535) || additional is { Length: >= MaximumCount })
            return false;

        HashSet<int> seen = [primary.Value];
        return additional is null || additional.All(port => port is >= 1 and <= 65535 && seen.Add(port));
    }

    // Resolve the ordinal against the immutable launch order, never the current challenge settings.
    internal static int? ProxyPortAt(this Container container, int entry) => entry switch
    {
        0 => container.Port,
        > 0 when container.AdditionalPorts is { } ports && entry <= ports.Length => ports[entry - 1],
        _ => null
    };

    internal static ContainerEntry[]? GetEntries(this Container container, bool includePorts = false)
    {
        if (container.AdditionalPorts is not { Length: > 0 } ports ||
            (!container.IsProxy && container.AdditionalPublicPorts?.Length != ports.Length))
            return null;

        var entries = new ContainerEntry[ports.Length + 1];
        entries[0] = new(includePorts ? container.Port : null, container.Entry);
        for (var i = 0; i < ports.Length; i++)
        {
            var entry = container.IsProxy ? container.Entry :
                $"{container.PublicIP ?? container.IP}:{container.AdditionalPublicPorts![i]}";
            entries[i + 1] = new(includePorts ? ports[i] : null, entry);
        }

        return entries;
    }
}

public sealed record ContainerEntry(
    [property: JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)] int? Port, string Entry);
