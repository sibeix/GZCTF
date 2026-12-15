namespace GZCTF.Models.Request.Game;

public class ContainerInfoModel
{
    /// <summary>
    /// Container status
    /// </summary>
    public ContainerStatus Status { get; set; } = ContainerStatus.Pending;

    /// <summary>
    /// Container creation time
    /// </summary>
    public DateTimeOffset StartedAt { get; set; } = DateTimeOffset.UtcNow;

    /// <summary>
    /// Expected container stop time
    /// </summary>
    public DateTimeOffset ExpectStopAt { get; set; } = DateTimeOffset.UtcNow + TimeSpan.FromHours(2);

    /// <summary>
    /// Challenge entry point
    /// </summary>
    public string Entry { get; set; } = string.Empty;

    public ContainerEntry[]? Entries { get; set; }

    internal static ContainerInfoModel FromContainer(Container container, bool includePorts = false) =>
        new()
        {
            Status = container.Status,
            StartedAt = container.StartedAt,
            ExpectStopAt = container.ExpectStopAt,
            Entries = container.GetEntries(includePorts),
            Entry = container.Entry
        };
}
