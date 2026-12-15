using GZCTF.Models.Internal;
using GZCTF.Services.Container.Manager;

namespace GZCTF.Services.Container;

/// <summary>
/// Carries one launch's extra ports through the provider's HTTP pipeline. Providers are singletons,
/// so parallel launches must never share a mutable list. A single-port launch bypasses this scope.
/// </summary>
internal sealed class PortPublication(int primary, int[] additional)
{
    private static readonly AsyncLocal<PortPublication?> Active = new();
    internal static PortPublication? Current => Active.Value;
    internal int Primary { get; } = primary;
    internal int[] Additional { get; } = additional;
    internal int[]? Published { get; set; }

    internal static async Task<Models.Data.Container?> LaunchAsync(IContainerManager manager,
        int[]? extra, ContainerConfig config, CancellationToken token)
    {
        if (extra is not { Length: > 0 })
            return await manager.CreateContainerAsync(config, token);
        if (!ChallengePorts.Valid(config.ExposedPort, extra))
            return null;

        var publication = new PortPublication(config.ExposedPort, [.. extra]);
        var previous = Active.Value;
        Models.Data.Container? instance;
        try
        {
            Active.Value = publication;
            instance = await manager.CreateContainerAsync(config, token);
        }
        finally
        {
            Active.Value = previous;
        }

        if (instance is null)
            return null;

        // Never save a partial mapping or silently return a single port after a provider change.
        if (instance.IsProxy ? publication.Published is not { Length: 0 } :
            publication.Published?.Length != extra.Length ||
            !ChallengePorts.Valid(instance.PublicPort, publication.Published))
        {
            await manager.DestroyContainerAsync(instance, CancellationToken.None);
            return null;
        }

        instance.AdditionalPorts = publication.Additional;
        instance.AdditionalPublicPorts = instance.IsProxy ? null : publication.Published;
        return instance;
    }
}

internal static class ChallengeContainerExtensions
{
    internal static Task<Models.Data.Container?> CreateChallengeContainerAsync(this IContainerManager manager,
        int[]? extra, ContainerConfig config, CancellationToken token) =>
        PortPublication.LaunchAsync(manager, extra, config, token);
}
