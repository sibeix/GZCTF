using System.Text.Json.Nodes;

namespace GZCTF.Services.Container.Provider;

internal sealed class KubernetesPortHandler : PortRequestHandler
{
    protected override async Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken token)
    {
        if (PortPublication.Current is not { } ports || request.Method != HttpMethod.Post)
            return await base.SendAsync(request, token);

        var path = request.RequestUri!.AbsolutePath;
        if (path.EndsWith("/pods", StringComparison.Ordinal))
        {
            await ExtendAsync(request, body =>
            {
                var declared = body["spec"]!["containers"]![0]!["ports"]!.AsArray();
                foreach (var port in ports.Additional)
                    declared.Add(new JsonObject { ["containerPort"] = port, ["protocol"] = "TCP" });
            }, token);
        }

        if (!path.EndsWith("/services", StringComparison.Ordinal))
            return await base.SendAsync(request, token);

        // Publish all ports atomically on the existing Service. No extra Service or patch RBAC is needed.
        await ExtendAsync(request, body =>
        {
            var declared = body["spec"]!["ports"]!.AsArray();
            declared[0]!["name"] = $"tcp-{ports.Primary}";
            foreach (var port in ports.Additional)
                declared.Add(new JsonObject
                {
                    ["name"] = $"tcp-{port}", ["protocol"] = "TCP", ["port"] = port, ["targetPort"] = port
                });
        }, token);

        var response = await base.SendAsync(request, token);
        if (!response.IsSuccessStatusCode)
            return response;

        var spec = JsonNode.Parse(await response.Content.ReadAsByteArrayAsync(token))?["spec"];
        if (spec?["ports"] is JsonArray published)
        {
            var mapped = ports.Additional.Select(port => published.FirstOrDefault(p =>
                p?["port"]?.GetValue<int>() == port)).ToArray();
            if (mapped.All(p => p is not null))
                ports.Published = spec["type"]?.ToString() == "ClusterIP" ? [] :
                    mapped.Select(p => p!["nodePort"]?.GetValue<int>() ?? 0).ToArray();
        }

        return response;
    }
}
