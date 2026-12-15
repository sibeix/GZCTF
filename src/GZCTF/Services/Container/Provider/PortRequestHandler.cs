using System.Net.Http.Headers;
using System.Text.Json;
using System.Text.Json.Nodes;

namespace GZCTF.Services.Container.Provider;

/// <summary>Extend just the ports on provider create requests. Leave the upstream lifecycle intact.</summary>
internal abstract class PortRequestHandler : DelegatingHandler
{
    protected static async Task ExtendAsync(HttpRequestMessage request, Action<JsonObject> extend,
        CancellationToken token)
    {
        var content = request.Content ?? throw new InvalidDataException("Missing provider request body.");
        var body = JsonNode.Parse(await content.ReadAsByteArrayAsync(token))!.AsObject();
        extend(body);
        var replacement = new ByteArrayContent(JsonSerializer.SerializeToUtf8Bytes(body));
        replacement.Headers.ContentType = content.Headers.ContentType ?? new MediaTypeHeaderValue("application/json");
        request.Content = replacement;
        content.Dispose();
    }
}
