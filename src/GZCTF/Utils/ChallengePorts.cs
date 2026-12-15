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

    // Authorize against the launch snapshot. A subsequent edit only affects new instances.
    internal static bool AllowsPort(this Container container, int? requested) =>
        requested is null || requested == container.Port || container.AdditionalPorts?.Contains(requested.Value) == true;

    internal static ContainerEntry[]? GetEntries(this Container container)
    {
        if (container.AdditionalPorts is not { Length: > 0 } ports ||
            (!container.IsProxy && container.AdditionalPublicPorts?.Length != ports.Length))
            return null;

        var entries = new ContainerEntry[ports.Length + 1];
        entries[0] = new(container.Port, container.Entry);
        for (var i = 0; i < ports.Length; i++)
        {
            var entry = container.IsProxy ? container.Entry :
                $"{container.PublicIP ?? container.IP}:{container.AdditionalPublicPorts![i]}";
            entries[i + 1] = new(ports[i], entry);
        }

        return entries;
    }
}

public sealed record ContainerEntry(int Port, string Entry);
