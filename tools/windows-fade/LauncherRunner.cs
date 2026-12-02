using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Text;
using System.Threading;

public sealed class LauncherProgress
{
    public string Message;
    public int Percent;
    public bool HasPercent;
}

public sealed class LauncherSnapshot
{
    public string AddedLog;
    public string StatusMessage;
    public int ProgressPercent;
    public bool HasProgressPercent;
    public bool Finished;
    public int ExitCode;
    public string ResultJson;
    public string Mode;
    public bool LogWriteFailed;
}

internal sealed class CheckLogWriter : IDisposable
{
    private const int Limit = 4 * 1024 * 1024;
    private readonly string path;
    private readonly object gate = new object();
    private FileStream stream;
    private int size;

    public CheckLogWriter(string logPath)
    {
        path = logPath;
        string folder = Path.GetDirectoryName(logPath);
        if (!string.IsNullOrEmpty(folder))
        {
            Directory.CreateDirectory(folder);
        }
        string temp = Path.Combine(folder ?? ".", "last-check-" + Guid.NewGuid().ToString("N") + ".tmp");
        File.WriteAllBytes(temp, new byte[0]);
        if (File.Exists(logPath))
        {
            File.Delete(logPath);
        }
        File.Move(temp, logPath);
        stream = new FileStream(logPath, FileMode.OpenOrCreate, FileAccess.ReadWrite, FileShare.Read);
    }

    public void Append(byte[] data, int count)
    {
        if (count <= 0) return;
        lock (gate)
        {
            if (stream == null) return;
            if (count >= Limit)
            {
                int offset = count - Limit;
                stream.SetLength(0);
                stream.Seek(0, SeekOrigin.Begin);
                stream.Write(data, offset, Limit);
                stream.Flush();
                size = Limit;
                return;
            }
            if (size + count > Limit)
            {
                int keep = Math.Min(size, Math.Min(Limit / 2, Limit - count));
                byte[] tail = new byte[keep];
                if (keep > 0)
                {
                    stream.Seek(size - keep, SeekOrigin.Begin);
                    int read = 0;
                    while (read < keep)
                    {
                        int n = stream.Read(tail, read, keep - read);
                        if (n <= 0) break;
                        read += n;
                    }
                    keep = read;
                }
                stream.SetLength(0);
                stream.Seek(0, SeekOrigin.Begin);
                if (keep > 0) stream.Write(tail, 0, keep);
                size = keep;
            }
            stream.Seek(0, SeekOrigin.End);
            stream.Write(data, 0, count);
            stream.Flush();
            size += count;
        }
    }

    public void Dispose()
    {
        lock (gate)
        {
            if (stream != null)
            {
                stream.Dispose();
                stream = null;
            }
        }
    }
}

internal sealed class ProgressParser
{
    private readonly bool checkMode;
    private readonly StringBuilder pending = new StringBuilder();
    private bool discardingLine;
    private bool reportStarted;
    private int reportPercent;

    public ProgressParser(bool isCheck)
    {
        checkMode = isCheck;
    }

    public List<LauncherProgress> Append(string text, bool finished)
    {
        List<LauncherProgress> updates = new List<LauncherProgress>();
        if (!string.IsNullOrEmpty(text))
        {
            pending.Append(text);
        }
        while (true)
        {
            string current = pending.ToString();
            int nl = current.IndexOf('\n');
            if (nl < 0) break;
            string line = current.Substring(0, nl).Trim('\r', '\n');
            pending.Remove(0, nl + 1);
            if (!discardingLine)
            {
                LauncherProgress item = ParseLine(line);
                if (item != null) updates.Add(item);
            }
            discardingLine = false;
        }
        if (finished && pending.Length > 0)
        {
            if (!discardingLine)
            {
                LauncherProgress item = ParseLine(pending.ToString().Trim('\r', '\n'));
                if (item != null) updates.Add(item);
            }
            pending.Clear();
        }
        else if (pending.Length > 65536)
        {
            pending.Clear();
            discardingLine = true;
        }
        return updates;
    }

    private LauncherProgress ParseLine(string line)
    {
        if (string.IsNullOrEmpty(line)) return null;
        if (checkMode)
        {
            string prefix = "[\u041e\u0442\u0447\u0451\u0442 ";
            if (line.StartsWith(prefix, StringComparison.Ordinal))
            {
                int close = line.IndexOf("%]", prefix.Length, StringComparison.Ordinal);
                int pct;
                if (close > prefix.Length && int.TryParse(line.Substring(prefix.Length, close - prefix.Length), out pct) && pct >= 0 && pct <= 100)
                {
                    reportStarted = true;
                    if (pct > reportPercent) reportPercent = pct;
                    string detail = line.Substring(close + 2).Trim();
                    LauncherProgress p = new LauncherProgress();
                    p.Message = string.Format("\u041e\u0442\u0447\u0451\u0442: {0}% \u00b7 {1}", reportPercent, detail);
                    p.Percent = reportPercent;
                    p.HasPercent = true;
                    return p;
                }
            }
            if (line.StartsWith("\u041f\u043e\u0434\u0433\u043e\u0442\u043e\u0432\u043a\u0430 \u0432\u0441\u0442\u0440\u043e\u0435\u043d\u043d\u044b\u0445 \u0444\u0440\u0430\u0433\u043c\u0435\u043d\u0442\u043e\u0432", StringComparison.Ordinal))
            {
                reportStarted = true;
                LauncherProgress p = new LauncherProgress();
                p.Message = "\u0413\u043e\u0442\u043e\u0432\u0438\u043c \u043e\u0442\u0447\u0451\u0442 \u0438 \u043a\u043e\u0440\u043e\u0442\u043a\u0438\u0435 \u0444\u0440\u0430\u0433\u043c\u0435\u043d\u0442\u044b \u0434\u043b\u044f \u043f\u0440\u043e\u0441\u043b\u0443\u0448\u0438\u0432\u0430\u043d\u0438\u044f\u2026";
                p.Percent = reportPercent;
                p.HasPercent = reportPercent > 0;
                return p;
            }
            if (!reportStarted && line.StartsWith("[", StringComparison.Ordinal))
            {
                int closeBracket = line.IndexOf(']');
                if (closeBracket > 1)
                {
                    string[] parts = line.Substring(1, closeBracket - 1).Split('/');
                    int current;
                    int total;
                    if (parts.Length == 2 && int.TryParse(parts[0], out current) && int.TryParse(parts[1], out total) && current > 0 && current <= total)
                    {
                        LauncherProgress p = new LauncherProgress();
                        p.Message = string.Format("\u041f\u0440\u043e\u0432\u0435\u0440\u044f\u0435\u043c \u0437\u0430\u043f\u0438\u0441\u044c {0} \u0438\u0437 {1}. \u041d\u0435\u0438\u0437\u043c\u0435\u043d\u0438\u0432\u0448\u0438\u0435\u0441\u044f \u0437\u0430\u043f\u0438\u0441\u0438 \u0431\u0435\u0440\u0451\u043c \u0438\u0437 \u0438\u0441\u0442\u043e\u0440\u0438\u0438.", current, total);
                        p.HasPercent = false;
                        return p;
                    }
                }
            }
            return null;
        }

        string updatePrefix = "[\u041e\u0431\u043d\u043e\u0432\u043b\u0435\u043d\u0438\u0435 ";
        if (line.StartsWith(updatePrefix, StringComparison.Ordinal))
        {
            int close = line.IndexOf("%]", updatePrefix.Length, StringComparison.Ordinal);
            int pct;
            if (close > updatePrefix.Length && int.TryParse(line.Substring(updatePrefix.Length, close - updatePrefix.Length), out pct) && pct >= 0 && pct <= 100)
            {
                LauncherProgress p = new LauncherProgress();
                p.Message = line.Substring(close + 2).Trim();
                p.Percent = pct;
                p.HasPercent = true;
                return p;
            }
        }
        string updateSimplePrefix = "[\u041e\u0431\u043d\u043e\u0432\u043b\u0435\u043d\u0438\u0435] ";
        if (line.StartsWith(updateSimplePrefix, StringComparison.Ordinal))
        {
            LauncherProgress p = new LauncherProgress();
            p.Message = line.Substring(updateSimplePrefix.Length).Trim();
            p.HasPercent = false;
            return p;
        }

        if (line.StartsWith("[", StringComparison.Ordinal))
        {
            int closeBracket = line.IndexOf(']');
            if (closeBracket > 1)
            {
                string[] parts = line.Substring(1, closeBracket - 1).Split('/');
                int current;
                int total;
                if (parts.Length == 2 && int.TryParse(parts[0], out current) && int.TryParse(parts[1], out total) && current > 0 && current <= total)
                {
                    string name = line.Substring(closeBracket + 1).Trim();
                    LauncherProgress p = new LauncherProgress();
                    p.Message = string.Format("\u041e\u0431\u0440\u0430\u0431\u0430\u0442\u044b\u0432\u0430\u0435\u043c {0} \u0438\u0437 {1}: {2}", current, total, name);
                    p.Percent = Math.Max(0, Math.Min(100, (current - 1) * 100 / total));
                    p.HasPercent = true;
                    return p;
                }
            }
        }
        return null;
    }
}

public sealed class LauncherRunner
{
    private readonly object gate = new object();
    private Process activeProcess;
    private string activeStopPath;
    private string activeTempDir;
    private string activeResultPath;
    private string activeMode;
    private StringBuilder logDelta = new StringBuilder();
    private string latestStatus;
    private int latestPercent;
    private bool hasLatestPercent;
    private bool finished;
    private int exitCode;
    private string resultJson;
    private bool logWriteFailed;
    private ProgressParser parser;
    private CheckLogWriter logWriter;

    public bool IsRunning
    {
        get
        {
            lock (gate)
            {
                return activeProcess != null && !finished;
            }
        }
    }

    public void Start(string exePath, string[] arguments, string logFilePath, bool isCheckMode, string mode)
    {
        lock (gate)
        {
            if (activeProcess != null && !finished)
            {
                throw new InvalidOperationException("Task already running");
            }
            string tempDir = Path.Combine(Path.GetTempPath(), "lena-run-" + Guid.NewGuid().ToString("N"));
            Directory.CreateDirectory(tempDir);
            string resultPath = Path.Combine(tempDir, "result.json");
            string stopPath = Path.Combine(tempDir, "stop");

            List<string> fullArgs = new List<string>(arguments);
            fullArgs.Add("--result");
            fullArgs.Add(resultPath);
            fullArgs.Add("--stop-file");
            fullArgs.Add(stopPath);

            ProcessStartInfo psi = new ProcessStartInfo();
            psi.FileName = exePath;
            psi.Arguments = BuildCommandLine(fullArgs);
            psi.UseShellExecute = false;
            psi.CreateNoWindow = true;
            psi.RedirectStandardOutput = true;
            psi.RedirectStandardError = true;

            activeTempDir = tempDir;
            activeResultPath = resultPath;
            activeStopPath = stopPath;
            activeMode = mode;
            logDelta.Clear();
            latestStatus = null;
            latestPercent = 0;
            hasLatestPercent = false;
            finished = false;
            exitCode = 0;
            resultJson = null;
            logWriteFailed = false;
            parser = new ProgressParser(isCheckMode);
            if (!string.IsNullOrEmpty(logFilePath))
            {
                try
                {
                    logWriter = new CheckLogWriter(logFilePath);
                }
                catch (Exception ex)
                {
                    logWriter = null;
                    logWriteFailed = true;
                    logDelta.Append("\u041d\u0435 \u0443\u0434\u0430\u043b\u043e\u0441\u044c \u0441\u043e\u0445\u0440\u0430\u043d\u0438\u0442\u044c \u0436\u0443\u0440\u043d\u0430\u043b: " + ex.Message + "\r\n");
                }
            }
            else
            {
                logWriter = null;
            }

            Process proc = new Process();
            proc.StartInfo = psi;
            try
            {
                proc.Start();
            }
            catch
            {
                if (logWriter != null)
                {
                    logWriter.Dispose();
                    logWriter = null;
                }
                try { Directory.Delete(tempDir, true); } catch { }
                throw;
            }
            activeProcess = proc;

            Thread runner = new Thread(delegate() { RunProcess(proc, tempDir, resultPath); });
            runner.IsBackground = true;
            runner.Start();
        }
    }

    private void RunProcess(Process proc, string tempDir, string resultPath)
    {
        Thread stdoutThread = new Thread(delegate() { ReadPipe(proc.StandardOutput.BaseStream); });
        Thread stderrThread = new Thread(delegate() { ReadPipe(proc.StandardError.BaseStream); });
        stdoutThread.IsBackground = true;
        stderrThread.IsBackground = true;
        stdoutThread.Start();
        stderrThread.Start();

        proc.WaitForExit();
        stdoutThread.Join();
        stderrThread.Join();

        int code = proc.ExitCode;
        string json = null;
        try
        {
            if (File.Exists(resultPath))
            {
                json = File.ReadAllText(resultPath, Encoding.UTF8);
            }
        }
        catch { }
        try { Directory.Delete(tempDir, true); } catch { }

        lock (gate)
        {
            if (logWriter != null)
            {
                try { logWriter.Dispose(); }
                catch (Exception ex)
                {
                    logWriteFailed = true;
                    logDelta.Append("\u041d\u0435 \u0443\u0434\u0430\u043b\u043e\u0441\u044c \u0437\u0430\u043a\u0440\u044b\u0442\u044c \u0436\u0443\u0440\u043d\u0430\u043b: " + ex.Message + "\r\n");
                }
                logWriter = null;
            }
            List<LauncherProgress> tail = parser.Append("", true);
            ApplyParsedUpdates(tail);
            resultJson = json;
            exitCode = code;
            finished = true;
            activeProcess = null;
        }
    }

    private void ReadPipe(Stream stream)
    {
        byte[] buffer = new byte[4096];
        Decoder decoder = Encoding.UTF8.GetDecoder();
        char[] chars = new char[4096];
        while (true)
        {
            int count;
            try
            {
                count = stream.Read(buffer, 0, buffer.Length);
            }
            catch
            {
                break;
            }
            if (count <= 0) break;
            int charCount = decoder.GetChars(buffer, 0, count, chars, 0, false);
            string text = charCount > 0 ? new string(chars, 0, charCount) : "";
            lock (gate)
            {
                if (logWriter != null)
                {
                    try { logWriter.Append(buffer, count); }
                    catch (Exception ex)
                    {
                        if (!logWriteFailed)
                        {
                            logWriteFailed = true;
                            logDelta.Append("\u041d\u0435 \u0443\u0434\u0430\u043b\u043e\u0441\u044c \u0441\u043e\u0445\u0440\u0430\u043d\u0438\u0442\u044c \u0436\u0443\u0440\u043d\u0430\u043b: " + ex.Message + "\r\n");
                        }
                    }
                }
                if (!string.IsNullOrEmpty(text))
                {
                    logDelta.Append(text.Replace("\r\n", "\n").Replace("\n", "\r\n"));
                    if (logDelta.Length > 262144)
                    {
                        logDelta.Remove(0, logDelta.Length - 262144);
                    }
                    ApplyParsedUpdates(parser.Append(text, false));
                }
            }
        }
        int finalChars = decoder.GetChars(buffer, 0, 0, chars, 0, true);
        if (finalChars > 0)
        {
            string tail = new string(chars, 0, finalChars);
            lock (gate)
            {
                logDelta.Append(tail.Replace("\r\n", "\n").Replace("\n", "\r\n"));
                ApplyParsedUpdates(parser.Append(tail, false));
            }
        }
    }

    private void ApplyParsedUpdates(List<LauncherProgress> updates)
    {
        for (int i = 0; i < updates.Count; i++)
        {
            LauncherProgress item = updates[i];
            latestStatus = item.Message;
            if (item.HasPercent)
            {
                hasLatestPercent = true;
                latestPercent = item.Percent;
            }
        }
    }

    public void RequestStop()
    {
        string stopPath;
        lock (gate)
        {
            stopPath = activeStopPath;
        }
        if (!string.IsNullOrEmpty(stopPath))
        {
            try { File.WriteAllText(stopPath, "stop"); } catch { }
        }
    }

    public void ForceKill()
    {
        Process proc;
        lock (gate)
        {
            proc = activeProcess;
        }
        if (proc != null)
        {
            try
            {
                if (!proc.HasExited) proc.Kill();
            }
            catch { }
        }
    }

    public LauncherSnapshot TakeSnapshot()
    {
        lock (gate)
        {
            LauncherSnapshot snap = new LauncherSnapshot();
            snap.AddedLog = logDelta.ToString();
            logDelta.Clear();
            snap.StatusMessage = latestStatus;
            latestStatus = null;
            snap.ProgressPercent = latestPercent;
            snap.HasProgressPercent = hasLatestPercent;
            snap.Finished = finished;
            snap.ExitCode = exitCode;
            snap.ResultJson = resultJson;
            snap.Mode = activeMode;
            snap.LogWriteFailed = logWriteFailed;
            return snap;
        }
    }

    private static string BuildCommandLine(List<string> args)
    {
        StringBuilder sb = new StringBuilder();
        for (int i = 0; i < args.Count; i++)
        {
            if (i > 0) sb.Append(' ');
            sb.Append(QuoteArgument(args[i]));
        }
        return sb.ToString();
    }

    private static string QuoteArgument(string arg)
    {
        if (arg == null) return "\"\"";
        if (arg.Length > 0 && arg.IndexOfAny(new char[] { ' ', '\t', '\n', '\v', '"' }) < 0)
        {
            return arg;
        }
        StringBuilder sb = new StringBuilder();
        sb.Append('"');
        int backslashes = 0;
        for (int i = 0; i < arg.Length; i++)
        {
            char c = arg[i];
            if (c == '\\')
            {
                backslashes++;
            }
            else if (c == '"')
            {
                sb.Append('\\', backslashes * 2 + 1);
                sb.Append('"');
                backslashes = 0;
            }
            else
            {
                if (backslashes > 0)
                {
                    sb.Append('\\', backslashes);
                    backslashes = 0;
                }
                sb.Append(c);
            }
        }
        if (backslashes > 0)
        {
            sb.Append('\\', backslashes * 2);
        }
        sb.Append('"');
        return sb.ToString();
    }
}
