using System.Text.Json.Nodes;
using Docker.DotNet.Handler.Abstractions;

namespace GZCTF.Services.Container.Provider;

// Docker.DotNet offers a handler factory on the authentication provider. Delegate authentication
// unchanged, including TLS and Basic Auth, and wrap only the resulting transport.
internal sealed class DockerPortTransport(IAuthProvider auth, bool publish) : IAuthProvider
{
    public bool TlsEnabled => auth.TlsEnabled;

    public HttpMessageHandler ConfigureHandler(HttpMessageHandler handler) =>
        new DockerPortHandler(publish) { InnerHandler = auth.ConfigureHandler(handler) };
}

internal sealed class DockerPortHandler(bool publish) : PortRequestHandler
{
    protected override async Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken token)
    {
        if (PortPublication.Current is not { } ports)
            return await base.SendAsync(request, token);

        var path = request.RequestUri!.AbsolutePath;
        if (request.Method == HttpMethod.Post && path.EndsWith("/containers/create", StringComparison.Ordinal))
        {
            if (publish)
                await ExtendAsync(request, body => AddBindings(body, ports.Additional), token);
            else
                ports.Published = []; // The proxy connects directly to the container network.
        }

        var response = await base.SendAsync(request, token);
        if (publish && response.IsSuccessStatusCode && request.Method == HttpMethod.Get &&
            path.Contains("/containers/", StringComparison.Ordinal) && path.EndsWith("/json", StringComparison.Ordinal))
        {
            // ReadAsByteArrayAsync buffers the inspect response for the original SDK consumer.
            var info = JsonNode.Parse(await response.Content.ReadAsByteArrayAsync(token));
            var bindings = info?["NetworkSettings"]?["Ports"];
            ports.Published = ports.Additional.Select(port =>
            {
                var mappings = bindings?[$"{port}/tcp"]?.AsArray();
                return int.TryParse(mappings?.FirstOrDefault()?["HostPort"]?.ToString(), out var host) ? host : 0;
            }).ToArray();
        }

        return response;
    }

    private static void AddBindings(JsonObject body, int[] ports)
    {
        var exposed = body["ExposedPorts"]!.AsObject();
        var bindings = body["HostConfig"]!["PortBindings"]!.AsObject();
        foreach (var port in ports)
        {
            exposed[$"{port}/tcp"] = new JsonObject();
            bindings[$"{port}/tcp"] = new JsonArray(new JsonObject { ["HostPort"] = "0" });
        }
    }
}
