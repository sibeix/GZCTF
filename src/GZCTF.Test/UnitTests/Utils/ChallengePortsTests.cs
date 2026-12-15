using System;
using System.Linq;
using System.Text.Json;
using GZCTF.Models.Data;
using GZCTF.Models.Request.Edit;
using GZCTF.Models.Request.Game;
using GZCTF.Models.Transfer;
using GZCTF.Utils;
using Xunit;

namespace GZCTF.Test.UnitTests.Utils;

public class ChallengePortsTests
{
    [Fact]
    public void ValidatePorts()
    {
        Assert.True(ChallengePorts.Valid(1, [65535]));
        Assert.True(ChallengePorts.Valid(80, null));
        Assert.True(ChallengePorts.Valid(80, Enumerable.Range(1, 15).ToArray()));
        Assert.False(ChallengePorts.Valid(80, Enumerable.Range(1, 16).ToArray()));
        Assert.False(ChallengePorts.Valid(0, null));
        Assert.False(ChallengePorts.Valid(null, [80]));
        Assert.False(ChallengePorts.Valid(80, [0]));
        Assert.False(ChallengePorts.Valid(80, [65536]));
        Assert.False(ChallengePorts.Valid(80, [80]));
        Assert.False(ChallengePorts.Valid(80, [443, 443]));
    }

    [Fact]
    public void OmissionPreservesPortsAndEmptyArrayClearsThem()
    {
        var challenge = new GameChallenge { Type = ChallengeType.StaticContainer, AdditionalExposePorts = [443] };
        challenge.Update(new ChallengeUpdateModel { Title = "Updated" });
        Assert.Equal(new[] { 443 }, challenge.AdditionalExposePorts);
        challenge.Update(new ChallengeUpdateModel { AdditionalExposePorts = [] });
        Assert.Null(challenge.AdditionalExposePorts);
        Assert.Equal(80, challenge.ExposePort);
    }

    [Fact]
    public void TransferRoundTripAndRejectDuplicate()
    {
        var challenge = new GameChallenge
        {
            Title = "Demo", Content = "Demo", ContainerImage = "demo", Type = ChallengeType.StaticContainer,
            AdditionalExposePorts = [443, 3000]
        };
        var transfer = challenge.ToTransfer();
        var restored = transfer.ToChallenge();
        Assert.Equal(challenge.AdditionalExposePorts, restored.AdditionalExposePorts);
        Assert.Equal(challenge.ExposePort, restored.ExposePort);
        TransferValidator.ValidateRecursive(transfer);
        transfer.Container!.AdditionalExposePorts = [80];
        Assert.Throws<InvalidOperationException>(() => TransferValidator.ValidateRecursive(transfer));
    }

    [Fact]
    public void DirectEntriesKeepPrimaryAndPairByConfiguredOrder()
    {
        var container = new Container { Port = 80, PublicIP = "demo", PublicPort = 30333 };
        var single = ContainerInfoModel.FromContainer(container);
        Assert.Equal("demo:30333", single.Entry);
        Assert.Null(single.Entries);
        container.AdditionalPorts = [443, 22];
        container.AdditionalPublicPorts = [30335, 30334];
        var multi = ContainerInfoModel.FromContainer(container);
        Assert.Equal(single.Entry, multi.Entry);
        Assert.All(multi.Entries!, address => Assert.Null(address.Port));
        Assert.Equal(new[] { "demo:30333", "demo:30335", "demo:30334" }, multi.Entries!.Select(e => e.Entry));
        var admin = ContainerInfoModel.FromContainer(container, includePorts: true);
        Assert.Equal(new ContainerEntry[]
        {
            new(80, single.Entry), new(443, "demo:30335"), new(22, "demo:30334")
        }, admin.Entries);
    }

    [Fact]
    public void PlayerJsonOmitsInternalPortsEvenWhenProxied()
    {
        var container = new Container { Id = Guid.NewGuid(), IsProxy = true, Port = 80, AdditionalPorts = [443] };
        var player = JsonSerializer.SerializeToElement(ContainerInfoModel.FromContainer(container), JsonSerializerOptions.Web);
        foreach (var address in player.GetProperty("entries").EnumerateArray())
        {
            Assert.False(address.TryGetProperty("port", out _));
            Assert.Equal(container.Id.ToString(), address.GetProperty("entry").GetString());
        }
    }

    [Fact]
    public void ProxyUsesOnlyTheInstanceSnapshot()
    {
        var container = new Container { Id = Guid.NewGuid(), IsProxy = true, Port = 80, AdditionalPorts = [443] };
        Assert.Equal(80, container.ProxyPortAt(0));
        Assert.Equal(443, container.ProxyPortAt(1));
        Assert.Null(container.ProxyPortAt(-1));
        Assert.Null(container.ProxyPortAt(2));
        Assert.Null(container.ProxyPortAt(443));
        Assert.All(container.GetEntries()!, entry => Assert.Equal(container.Id.ToString(), entry.Entry));
    }
}
