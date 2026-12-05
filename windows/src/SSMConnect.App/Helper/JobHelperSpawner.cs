using System.ComponentModel;
using System.IO;
using System.Diagnostics;
using System.Text;

namespace SSMConnect.App.Helper;

/// <summary>
/// Starts the bundled helper as the shell's child, connected only by anonymous stdin/stdout
/// pipes, inside a new kill-on-close job; diagnostics on stderr go to the shell's log.
/// </summary>
public sealed class JobHelperSpawner(string helperPath, string build, Action<string>? diagnostics = null) : IHelperSpawner
{
    sealed class Connection(Process process, JobObject job) : IHelperConnection
    {
        public Process Process { get; } = process;
        public JobObject Job { get; } = job;
        public Stream Input => Process.StandardInput.BaseStream;
        public Stream Output => Process.StandardOutput.BaseStream;
        public Task Exited { get; } = process.WaitForExitAsync();

        public ValueTask DisposeAsync()
        {
            Job.Dispose();
            Process.Dispose();
            return ValueTask.CompletedTask;
        }
    }

    public Task<IHelperConnection> StartAsync(CancellationToken cancellationToken)
    {
        CheckInstalledBuild();
        var job = new JobObject();
        Process? process = null;
        try
        {
            var info = new ProcessStartInfo(helperPath)
            {
                UseShellExecute = false,
                CreateNoWindow = true,
                RedirectStandardInput = true,
                RedirectStandardOutput = true,
                RedirectStandardError = true,
            };
            process = Process.Start(info) ?? throw new InvalidOperationException("The helper did not start.");
            job.Assign(process);
            process.ErrorDataReceived += (_, line) => { if (line.Data is not null) diagnostics?.Invoke(line.Data); };
            process.BeginErrorReadLine();
            return Task.FromResult<IHelperConnection>(new Connection(process, job));
        }
        catch
        {
            job.Dispose();
            if (process is not null)
            {
                // Assignment may have failed before the process was placed inside the job.
                try { process.Kill(entireProcessTree: true); }
                catch (Exception error) when (error is InvalidOperationException or Win32Exception) { }
                finally { process.Dispose(); }
            }
            throw;
        }
    }

    void CheckInstalledBuild()
    {
        try
        {
            using var binary = new FileStream(helperPath, FileMode.Open, FileAccess.Read, FileShare.Read | FileShare.Delete);
            var marker = Encoding.UTF8.GetBytes($"ssm-connect-build:{build};");
            var buffer = new byte[64 * 1024 + marker.Length];
            var carry = 0;
            int count;
            while ((count = binary.Read(buffer.AsSpan(carry))) > 0)
            {
                var bytes = buffer.AsSpan(0, carry + count);
                if (bytes.IndexOf(marker) >= 0) return;
                carry = Math.Min(marker.Length - 1, bytes.Length);
                bytes[^carry..].CopyTo(buffer);
            }
            throw new HelperStartException(HelperHostStatus.Updated, HelperHost.UpdatedMessage);
        }
        catch (Exception error) when (error is FileNotFoundException or DirectoryNotFoundException)
        {
            throw new HelperStartException(HelperHostStatus.Updated, HelperHost.RemovedMessage);
        }
    }

    public Task TerminateAndWaitEmptyAsync(IHelperConnection connection, CancellationToken cancellationToken) =>
        ((Connection)connection).Job.TerminateAndWaitEmptyAsync(cancellationToken);
}
