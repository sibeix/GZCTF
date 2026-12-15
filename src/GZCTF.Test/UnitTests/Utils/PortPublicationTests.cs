using System.Linq;
using System.Threading;
using System.Threading.Tasks;
using GZCTF.Models.Data;
using GZCTF.Models.Internal;
using GZCTF.Services.Container;
using GZCTF.Services.Container.Manager;
using Xunit;

namespace GZCTF.Test.UnitTests.Utils;

public class PortPublicationTests
{
    private sealed class Manager(bool publish) : IContainerManager
    {
        public int Removed { get; private set; }

        public async Task<Container?> CreateContainerAsync(ContainerConfig config, CancellationToken token = default)
        {
            await Task.Yield();
            if (PortPublication.Current is { } scope && publish)
                scope.Published = scope.Additional.Select(p => p + 10000).ToArray();
            return new Container { Port = config.ExposedPort, PublicPort = 30000 };
        }

        public Task DestroyContainerAsync(Container container, CancellationToken token = default)
        {
            Removed++;
            return Task.CompletedTask;
        }
    }

    [Fact]
    public async Task ConcurrentLaunchesUseIndependentMappings()
    {
        var manager = new Manager(true);
        await Task.WhenAll(Enumerable.Range(1, 32).Select(async port =>
        {
            var result = await manager.CreateChallengeContainerAsync([port], new() { ExposedPort = 80 },
                TestContext.Current.CancellationToken);
            Assert.Equal(new[] { port }, result!.AdditionalPorts);
            Assert.Equal(new[] { port + 10000 }, result.AdditionalPublicPorts);
            Assert.Null(PortPublication.Current);
        }));
        Assert.Equal(0, manager.Removed);
    }

    [Fact]
    public async Task MissingMappingRemovesOnlyTheIncompleteInstance()
    {
        var manager = new Manager(false);
        var config = new ContainerConfig { ExposedPort = 80 };
        var token = TestContext.Current.CancellationToken;
        Assert.NotNull(await manager.CreateChallengeContainerAsync(null, config, token));
        Assert.Null(await manager.CreateChallengeContainerAsync([443], config, token));
        Assert.Equal(1, manager.Removed);
        Assert.Null(PortPublication.Current);
    }
}
