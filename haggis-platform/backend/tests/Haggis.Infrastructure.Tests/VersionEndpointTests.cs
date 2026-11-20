using System.Net;
using System.Net.WebSockets;
using System.Text.Json;
using Microsoft.AspNetCore.Mvc.Testing;
using NUnit.Framework;

namespace Haggis.Infrastructure.Tests;

public class VersionEndpointTests
{
    [Test]
    public async Task VersionSocket_ReturnsRunningAssemblyVersion()
    {
        await using var factory = new WebApplicationFactory<Program>();
        using var timeout = new CancellationTokenSource(TimeSpan.FromSeconds(5));
        using var socket = await factory.Server.CreateWebSocketClient()
            .ConnectAsync(new Uri("ws://localhost/ws/version"), timeout.Token);
        var buffer = new byte[1024];
        var result = await socket.ReceiveAsync(new ArraySegment<byte>(buffer), timeout.Token);
        Assert.That(result.MessageType, Is.EqualTo(WebSocketMessageType.Text));
        Assert.That(result.EndOfMessage, Is.True);
        using var json = JsonDocument.Parse(buffer.AsMemory(0, result.Count));
        var expected = System.Reflection.CustomAttributeExtensions
            .GetCustomAttribute<System.Reflection.AssemblyInformationalVersionAttribute>(typeof(Program).Assembly)!
            .InformationalVersion;
        Assert.That(json.RootElement.GetProperty("version").GetString(), Is.EqualTo(expected));
        Assert.That(expected, Does.Match(@"^backend-\d{8}-\d{3,}$"));
    }

    [Test]
    public async Task VersionEndpoint_RejectsPlainHttp()
    {
        await using var factory = new WebApplicationFactory<Program>();
        using var client = factory.CreateClient();
        using var response = await client.GetAsync("/ws/version");
        Assert.That(response.StatusCode, Is.EqualTo(HttpStatusCode.BadRequest));
    }
}
