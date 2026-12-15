using System;
using System.Linq;
using System.Net;
using System.Net.Http.Json;
using System.Text.Json;
using System.Threading.Tasks;
using GZCTF.Integration.Test.Base;
using GZCTF.Models.Data;
using GZCTF.Models.Request.Account;
using GZCTF.Models.Request.Edit;
using GZCTF.Models.Request.Game;
using GZCTF.Repositories.Interface;
using GZCTF.Utils;
using Microsoft.Extensions.DependencyInjection;
using Xunit;

namespace GZCTF.Integration.Test.Tests.Api;

[Collection(nameof(IntegrationTestCollection))]
public class MultiPortTests(GZCTFApplicationFactory factory, ITestOutputHelper output)
{
    [Fact]
    public async Task EditLaunchReloadAndClear()
    {
        var token = TestContext.Current.CancellationToken;
        var json = new JsonSerializerOptions(JsonSerializerDefaults.Web)
        {
            Converters = { new DateTimeOffsetJsonConverter() }
        };
        const string password = "Ports@Test123";
        var admin = await TestDataSeeder.CreateUserAsync(factory.Services, TestDataSeeder.RandomName(), password,
            role: Role.Admin, token: token);
        var game = await TestDataSeeder.CreateGameAsync(factory.Services, "Port test", token: token);
        using var scope = factory.Services.CreateScope();
        var entity = await scope.ServiceProvider.GetRequiredService<IGameRepository>().GetGameById(game.Id, token);
        var challenge = await scope.ServiceProvider.GetRequiredService<IGameChallengeRepository>()
            .CreateChallenge(entity!, new GameChallenge
            {
                Title = "Port test", Content = "Test", GameId = game.Id, Type = ChallengeType.DynamicContainer,
                ContainerImage = "ghcr.io/gzctf/challenge-base/echo:latest", ExposePort = 8080, IsEnabled = true
            }, token);
        using var client = factory.CreateClient();
        (await client.PostAsJsonAsync("/api/Account/LogIn", new LoginModel
            { UserName = admin.UserName, Password = password }, token)).EnsureSuccessStatusCode();
        var path = $"/api/Edit/Games/{game.Id}/Challenges/{challenge.Id}";
        var launch = $"{path}/Container";
        var ports = new[] { 70, 9090 };
        (await client.PutAsJsonAsync(path, new { additionalExposePorts = ports }, token)).EnsureSuccessStatusCode();
        var bad = await client.PutAsJsonAsync(path, new { exposePort = 70 }, token);
        Assert.Equal(HttpStatusCode.BadRequest, bad.StatusCode);
        (await client.PutAsJsonAsync(path, new { title = "Renamed" }, token)).EnsureSuccessStatusCode();
        var details = await client.GetFromJsonAsync<ChallengeEditDetailModel>(path, json, token);
        Assert.Equal(ports, details!.AdditionalExposePorts);
        var result = await client.PostAsync(launch, null, token);
        result.EnsureSuccessStatusCode();
        try
        {
            var instance = await result.Content.ReadFromJsonAsync<ContainerInfoModel>(json, token);
            Assert.NotNull(instance?.Entries);
            Assert.Equal(instance.Entry, instance.Entries[0].Entry);
            Assert.Equal(new[] { 8080, 70, 9090 }, instance.Entries.Select(e => e.Port.GetValueOrDefault()));
            await ContainerHelper.WaitAdminContainerAsync(factory.Services, challenge.Id, output);
            // Only the second port serves the official echo fixture. Falling back to the first must fail.
            var reply = await ContainerHelper.FetchFlag(instance.Entries[1].Entry, factory.Server, true, entryIndex: 1);
            Assert.Equal("flag{GZCTF_dynamic_flag_test}", reply);
            (await client.PutAsJsonAsync(path, new { additionalExposePorts = Array.Empty<int>() }, token))
                .EnsureSuccessStatusCode();
            details = await client.GetFromJsonAsync<ChallengeEditDetailModel>(path, json, token);
            Assert.Null(details!.AdditionalExposePorts);
            Assert.Equal(instance.Entries, details.TestContainer!.Entries);
        }
        finally
        {
            (await client.DeleteAsync(launch, token)).EnsureSuccessStatusCode();
        }
    }
}
