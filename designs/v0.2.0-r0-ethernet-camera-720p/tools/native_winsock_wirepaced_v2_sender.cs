// Native Winsock CAM0 sender used by the PC -> FPGA video path.
//
// This intentionally keeps the same CAM0/RGB565 wire format as
// pc_video_sender_a092.py, but moves the per-datagram packetization and
// send() loop out of Python.  It uses ws2_32.dll directly rather than the
// .NET Socket wrapper.  Camera frames may be supplied through the named
// shared-memory mode; Python then only performs capture/conversion and never
// constructs or sends UDP datagrams.
using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Diagnostics;
using System.IO;
using System.IO.MemoryMappedFiles;
using System.Globalization;
using System.Net;
using System.Runtime.InteropServices;
using System.Threading;

internal static class NativeWinsockSenderA092
{
    private const int AF_INET = 2;
    private const int SOCK_DGRAM = 2;
    private const int IPPROTO_UDP = 17;
    private const int SOL_SOCKET = unchecked((int)0xffff);
    private const int SO_SNDBUF = 0x1001;
    private const int WSAENOBUFS = 10055;
    private const int INVALID_SOCKET = -1;
    private const int CAM_HEADER_BYTES = 20;

    [StructLayout(LayoutKind.Sequential)]
    private struct WsaData
    {
        public ushort wVersion;
        public ushort wHighVersion;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 257)] public string szDescription;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 129)] public string szSystemStatus;
        public ushort iMaxSockets;
        public ushort iMaxUdpDg;
        public IntPtr lpVendorInfo;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct SockAddrIn
    {
        public short sin_family;
        public ushort sin_port;
        public uint sin_addr;
        [MarshalAs(UnmanagedType.ByValArray, SizeConst = 8)] public byte[] sin_zero;
    }

    [DllImport("ws2_32.dll", CallingConvention = CallingConvention.StdCall)]
    private static extern int WSAStartup(ushort version, out WsaData data);

    [DllImport("ws2_32.dll", CallingConvention = CallingConvention.StdCall)]
    private static extern int WSACleanup();

    [DllImport("ws2_32.dll", CallingConvention = CallingConvention.StdCall)]
    private static extern IntPtr socket(int af, int type, int protocol);

    [DllImport("ws2_32.dll", CallingConvention = CallingConvention.StdCall)]
    private static extern int closesocket(IntPtr s);

    [DllImport("ws2_32.dll", CallingConvention = CallingConvention.StdCall)]
    private static extern int bind(IntPtr s, ref SockAddrIn name, int namelen);

    [DllImport("ws2_32.dll", CallingConvention = CallingConvention.StdCall)]
    private static extern int connect(IntPtr s, ref SockAddrIn name, int namelen);

    [DllImport("ws2_32.dll", CallingConvention = CallingConvention.StdCall)]
    private static extern int setsockopt(IntPtr s, int level, int optname, ref int optval, int optlen);

    [DllImport("ws2_32.dll", CallingConvention = CallingConvention.StdCall)]
    private static extern int getsockopt(IntPtr s, int level, int optname, out int optval, ref int optlen);

    [DllImport("ws2_32.dll", CallingConvention = CallingConvention.StdCall)]
    private static extern int send(IntPtr s, IntPtr buf, int len, int flags);

    [DllImport("ws2_32.dll", CallingConvention = CallingConvention.StdCall)]
    private static extern int WSAGetLastError();

    [DllImport("winmm.dll")]
    private static extern uint timeBeginPeriod(uint period);

    [DllImport("winmm.dll")]
    private static extern uint timeEndPeriod(uint period);

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern IntPtr CreateWaitableTimerExW(IntPtr attributes, string name, uint flags, uint access);

    [DllImport("kernel32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool SetWaitableTimer(IntPtr timer, ref long dueTime, int period,
                                               IntPtr completion, IntPtr argument, bool resume);

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern uint WaitForSingleObject(IntPtr handle, uint milliseconds);

    [DllImport("kernel32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool CloseHandle(IntPtr handle);

    private sealed class Options
    {
        public string TargetIp = "169.254.82.2";
        public string BindIp = "169.254.82.148";
        public int Port = 5000;
        public int Width = 1280;
        public int Height = 720;
        public double Fps = 30.0;
        public int Frames = 60;
        public int Payload = 1400;
        public int SendBuffer = 262144;
        public double PacketGapUs = 0.0;
        public double PacketPeriodUs = 0.0;
        // A late frame must not immediately burst into the next one before
        // the NIC drains its queue and the FPGA commits the previous W0 EOF.
        // Opt-in for controlled comparison; legacy callers retain zero guard.
        public double FrameIdleUs = 0.0;
        public string FrameTimingLog = "";
        public uint TimerPeriodMs = 0;
        public string WaitMode = "legacy";
        public bool StdinFrames = false;
        public bool SharedMemoryFrames = false;
        public bool DebugTiming = false;
        public string SharedName = "";
        public bool EpochPattern = false;
        public uint PatternEpoch = 0, PatternPhase = 1;
    }

    private sealed class SharedFrameSource : IDisposable
    {
        private readonly int frameBytes;
        private readonly MemoryMappedFile map;
        private readonly MemoryMappedViewAccessor view;
        private readonly EventWaitHandle[] ready;
        private readonly EventWaitHandle[] done;
        private int nextSlot = 0;

        public SharedFrameSource(string name, int frameBytes)
        {
            this.frameBytes = frameBytes;
            map = MemoryMappedFile.CreateOrOpen(name, (long)frameBytes * 2,
                                                MemoryMappedFileAccess.ReadWrite);
            view = map.CreateViewAccessor(0, (long)frameBytes * 2,
                                          MemoryMappedFileAccess.ReadWrite);
            ready = new EventWaitHandle[2];
            done = new EventWaitHandle[2];
            for (int i = 0; i < 2; ++i)
            {
                ready[i] = new EventWaitHandle(false, EventResetMode.AutoReset,
                                                name + ".ready." + i);
                done[i] = new EventWaitHandle(true, EventResetMode.AutoReset,
                                               name + ".done." + i);
            }
        }

        public unsafe byte* AcquireFrame(out int slot)
        {
            // The producer publishes alternating slots. WaitAny is NOT FIFO:
            // if both events are set it prefers slot0, replaying 0,2,1,4,3...
            // after a sender stall. Consume the known publication order.
            slot = nextSlot;
            ready[slot].WaitOne();
            nextSlot ^= 1;
            byte* mapped = null;
            view.SafeMemoryMappedViewHandle.AcquirePointer(ref mapped);
            return mapped + view.PointerOffset + (long)slot * frameBytes;
        }

        public void ReleasePointer()
        {
            view.SafeMemoryMappedViewHandle.ReleasePointer();
        }

        public void Release(int slot)
        {
            done[slot].Set();
        }

        public void Dispose()
        {
            for (int i = 0; i < 2; ++i)
            {
                if (ready[i] != null) ready[i].Dispose();
                if (done[i] != null) done[i].Dispose();
            }
            if (view != null) view.Dispose();
            if (map != null) map.Dispose();
        }
    }

    private static void Usage()
    {
        Console.WriteLine("native_winsock_sender_a092.exe [options]");
        Console.WriteLine("  --target-ip IP --bind-ip IP --target-port N");
        Console.WriteLine("  --width N --height N --fps N --frames N");
        Console.WriteLine("  --payload-size N --send-buffer-bytes N --packet-gap-us N");
        Console.WriteLine("  --frame-idle-us N  minimum idle after the last send call of each frame");
        Console.WriteLine("  --frame-timing-log PATH  per-frame QPC timing CSV (not wire timestamps)");
        Console.WriteLine("  --timer-period-ms 0|1  optional process timer request, paired on exit");
        Console.WriteLine("  --wait-mode legacy|high-res  optional owned high-resolution waitable timer");
        Console.WriteLine("  --stdin-rgb565     read one raw RGB565 frame per stdin record");
        Console.WriteLine("  --shared-memory-rgb565 --shared-name NAME");
        Console.WriteLine("  --debug-timing     print per-frame input/copy/send timings");
    }

    private static string Next(Dictionary<string, string> values, string key, string fallback)
    {
        string value;
        return values.TryGetValue(key, out value) ? value : fallback;
    }

    private static Options Parse(string[] args)
    {
        var values = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
        for (int i = 0; i < args.Length; ++i)
        {
            if (args[i] == "--help" || args[i] == "-h")
            {
                Usage();
                Environment.Exit(0);
            }
            if (args[i].Equals("--stdin-rgb565", StringComparison.OrdinalIgnoreCase))
            {
                values[args[i]] = "1";
                continue;
            }
            if (args[i].Equals("--shared-memory-rgb565", StringComparison.OrdinalIgnoreCase))
            {
                values[args[i]] = "1";
                continue;
            }
            if (args[i].Equals("--debug-timing", StringComparison.OrdinalIgnoreCase))
            {
                values[args[i]] = "1";
                continue;
            }
            if (!args[i].StartsWith("--", StringComparison.Ordinal) || i + 1 >= args.Length)
                throw new ArgumentException("options must use --name value");
            values[args[i]] = args[++i];
        }
        var o = new Options();
        o.TargetIp = Next(values, "--target-ip", o.TargetIp);
        o.BindIp = Next(values, "--bind-ip", o.BindIp);
        o.Port = Int32.Parse(Next(values, "--target-port", o.Port.ToString(CultureInfo.InvariantCulture)), CultureInfo.InvariantCulture);
        o.Width = Int32.Parse(Next(values, "--width", o.Width.ToString(CultureInfo.InvariantCulture)), CultureInfo.InvariantCulture);
        o.Height = Int32.Parse(Next(values, "--height", o.Height.ToString(CultureInfo.InvariantCulture)), CultureInfo.InvariantCulture);
        o.Fps = Double.Parse(Next(values, "--fps", o.Fps.ToString(CultureInfo.InvariantCulture)), CultureInfo.InvariantCulture);
        o.Frames = Int32.Parse(Next(values, "--frames", o.Frames.ToString(CultureInfo.InvariantCulture)), CultureInfo.InvariantCulture);
        o.Payload = Int32.Parse(Next(values, "--payload-size", o.Payload.ToString(CultureInfo.InvariantCulture)), CultureInfo.InvariantCulture);
        o.SendBuffer = Int32.Parse(Next(values, "--send-buffer-bytes", o.SendBuffer.ToString(CultureInfo.InvariantCulture)), CultureInfo.InvariantCulture);
        o.PacketGapUs = Double.Parse(Next(values, "--packet-gap-us", o.PacketGapUs.ToString(CultureInfo.InvariantCulture)), CultureInfo.InvariantCulture);
        o.PacketPeriodUs = Double.Parse(Next(values,"--packet-period-us","0"),CultureInfo.InvariantCulture);
        if(Double.IsNaN(o.PacketPeriodUs)||Double.IsInfinity(o.PacketPeriodUs)||o.PacketPeriodUs<0)
            throw new ArgumentException("invalid packet start period");
        o.FrameIdleUs = Double.Parse(Next(values, "--frame-idle-us", "0"), CultureInfo.InvariantCulture);
        o.FrameTimingLog = Next(values, "--frame-timing-log", "");
        o.TimerPeriodMs = UInt32.Parse(Next(values, "--timer-period-ms", "0"), CultureInfo.InvariantCulture);
        o.WaitMode = Next(values, "--wait-mode", "legacy");
        o.StdinFrames = values.ContainsKey("--stdin-rgb565");
        o.SharedMemoryFrames = values.ContainsKey("--shared-memory-rgb565");
        o.DebugTiming = values.ContainsKey("--debug-timing");
        o.SharedName = Next(values, "--shared-name", "");
        o.EpochPattern = Next(values, "--epoch-pattern", "0") == "1";
        o.PatternEpoch = UInt32.Parse(Next(values,"--pattern-epoch","0"),CultureInfo.InvariantCulture);
        o.PatternPhase = UInt32.Parse(Next(values,"--pattern-phase","1"),CultureInfo.InvariantCulture);
        if (o.EpochPattern && (o.StdinFrames || o.SharedMemoryFrames || o.PatternPhase > 1
                              || o.Width * o.Height * 2 < 32))
            throw new ArgumentException("invalid native epoch pattern input");
        if (o.StdinFrames && o.SharedMemoryFrames)
            throw new ArgumentException("choose one frame input mode");
        if (o.SharedMemoryFrames && String.IsNullOrEmpty(o.SharedName))
            throw new ArgumentException("--shared-name is required with shared-memory input");
        if (o.Width <= 0 || o.Height <= 0 || o.Width > 65535 || o.Height > 65535 ||
            o.Frames < 0 || o.Fps <= 0 || o.Payload < 256 || o.Payload > 1400 ||
            (o.Payload & 1) != 0 || o.SendBuffer < 4096 || o.Port < 1 || o.Port > 65535 ||
            Double.IsNaN(o.PacketGapUs) || Double.IsInfinity(o.PacketGapUs) || o.PacketGapUs < 0 ||
            Double.IsNaN(o.FrameIdleUs) || Double.IsInfinity(o.FrameIdleUs) || o.FrameIdleUs < 0 ||
            o.TimerPeriodMs > 1 || (o.WaitMode != "legacy" && o.WaitMode != "high-res"))
            throw new ArgumentException("invalid geometry, rate, payload, port or send buffer");
        IPAddress.Parse(o.TargetIp);
        IPAddress.Parse(o.BindIp);
        return o;
    }

    private static ushort Htons(ushort value)
    {
        return (ushort)((value << 8) | (value >> 8));
    }

    private static uint AddressValue(string text)
    {
        byte[] b = IPAddress.Parse(text).GetAddressBytes();
        // sockaddr_in is laid out in host memory.  This value produces the
        // network-order address bytes A.B.C.D on little-endian Windows.
        return (uint)(b[0] | (b[1] << 8) | (b[2] << 16) | (b[3] << 24));
    }

    private static SockAddrIn Address(string ip, int port)
    {
        return new SockAddrIn {
            sin_family = AF_INET,
            sin_port = Htons((ushort)port),
            sin_addr = AddressValue(ip),
            sin_zero = new byte[8]
        };
    }

    private static void Put16(byte[] b, int at, int value)
    {
        b[at] = (byte)(value >> 8);
        b[at + 1] = (byte)value;
    }

    private static void Put32(byte[] b, int at, uint value)
    {
        b[at] = (byte)(value >> 24);
        b[at + 1] = (byte)(value >> 16);
        b[at + 2] = (byte)(value >> 8);
        b[at + 3] = (byte)value;
    }

    private static byte[] MakeEpochPattern(int width, int height)
    {
        byte[] raw = new byte[width*height*2];
        for(int y=0;y<height;y++) for(int x=0;x<width;x++) {
            ushort v=unchecked((ushort)(((x*37+y*149)^((x>>3)*0x1357)^0xA53C)));
            int p=(y*width+x)*2; raw[p]=(byte)(v>>8); raw[p+1]=(byte)v;
        }
        return raw;
    }
    private static unsafe void Put32Pointer(byte* p,uint v) {
        p[0]=(byte)(v>>24);p[1]=(byte)(v>>16);p[2]=(byte)(v>>8);p[3]=(byte)v;
    }
    private static unsafe void MarkEpochFrame(IntPtr first,Options o,uint fid) {
        // Actual RGB565 pixels, NOT CAM0 header ID alone. Same SV17 format as
        // native_r0_pattern_source.py; complemented fields detect marker damage.
        byte* p=(byte*)first.ToPointer()+CAM_HEADER_BYTES;
        p[0]=(byte)'S';p[1]=(byte)'V';p[2]=(byte)'1';p[3]=(byte)'7';
        Put32Pointer(p+4,o.PatternEpoch);Put32Pointer(p+8,o.PatternPhase);
        Put32Pointer(p+12,fid);Put32Pointer(p+16,~fid);
        Put32Pointer(p+20,~o.PatternEpoch);Put32Pointer(p+24,~o.PatternPhase);
        Put32Pointer(p+28,0x2a95c36e);
    }

    private static byte[] MakeColorbar(int width, int height)
    {
        // RGB565 big-endian values corresponding to the Python BGR colorbar.
        ushort[] colors = { 0x0000, 0xffff, 0xf800, 0x07e0,
                            0x001f, 0xffe0, 0x07ff, 0xf81f };
        byte[] raw = new byte[width * height * 2];
        int p = 0;
        for (int y = 0; y < height; ++y)
        {
            for (int x = 0; x < width; ++x)
            {
                int bar = (x * colors.Length) / width;
                ushort value = colors[bar];
                raw[p++] = (byte)(value >> 8);
                raw[p++] = (byte)value;
            }
        }
        return raw;
    }

    private static IntPtr[] MakePackets(byte[] raw, Options o, out int total)
    {
        total = (raw.Length + o.Payload - 1) / o.Payload;
        if (total > 65535) throw new InvalidOperationException("too many packets");
        IntPtr[] pointers = new IntPtr[total];
        try
        {
            for (int packet = 0; packet < total; ++packet)
            {
                int offset = packet * o.Payload;
                int length = Math.Min(o.Payload, raw.Length - offset);
                byte[] proper = new byte[20 + length];
                proper[0] = (byte)'C'; proper[1] = (byte)'A'; proper[2] = (byte)'M'; proper[3] = (byte)'0';
                Put32(proper, 4, 0);
                Put16(proper, 8, packet);
                Put16(proper, 10, total);
                Put16(proper, 12, o.Width);
                Put16(proper, 14, o.Height);
                proper[16] = 1; proper[17] = 0;
                Put16(proper, 18, length);
                Buffer.BlockCopy(raw, offset, proper, 20, length);
                pointers[packet] = Marshal.AllocHGlobal(proper.Length);
                Marshal.Copy(proper, 0, pointers[packet], proper.Length);
            }
            return pointers;
        }
        catch
        {
            for (int i = 0; i < pointers.Length; ++i)
                if (pointers[i] != IntPtr.Zero) Marshal.FreeHGlobal(pointers[i]);
            throw;
        }
    }

    private static unsafe void UpdatePacketPayloads(byte* source, IntPtr[] packets,
                                                    int frameBytes, Options o, int total)
    {
        for (int packet = 0; packet < total; ++packet)
        {
            int offset = packet * o.Payload;
            int length = Math.Min(o.Payload, frameBytes - offset);
            byte* destination = (byte*)IntPtr.Add(packets[packet], CAM_HEADER_BYTES).ToPointer();
            Buffer.MemoryCopy(source + offset, destination, length, length);
        }
    }

    private static unsafe void UpdatePacketPayloads(byte[] raw, IntPtr[] packets, Options o, int total)
    {
        fixed (byte* source = raw)
            UpdatePacketPayloads(source, packets, raw.Length, o, total);
    }

    private static bool ReadExact(Stream input, byte[] buffer)
    {
        int offset = 0;
        while (offset < buffer.Length)
        {
            int n = input.Read(buffer, offset, buffer.Length - offset);
            if (n <= 0) return false;
            offset += n;
        }
        return true;
    }

    private static int SendPacket(IntPtr s, IntPtr packet, int length, ref long retries)
    {
        while (true)
        {
            int sent = send(s, packet, length, 0);
            if (sent >= 0) return sent;
            int error = WSAGetLastError();
            if (error != WSAENOBUFS)
                throw new Win32Exception(error, "Winsock send failed");
            ++retries;
            Thread.Sleep(1);
        }
    }

    private static long NowTicks()
    {
        return Stopwatch.GetTimestamp();
    }

    private static void WaitUntil(long targetTicks, IntPtr highResTimer)
    {
        long frequency = Stopwatch.Frequency;
        while (true)
        {
            long remaining = targetTicks - NowTicks();
            if (remaining <= 0) return;
            if (highResTimer != IntPtr.Zero)
            {
                // Relative waitable timer units are100ns, negative for relative
                // due time. QPC still verifies the guard if a wake happens early.
                long due = -Math.Max(1, (long)Math.Ceiling(remaining * 10000000.0 / frequency));
                if (!SetWaitableTimer(highResTimer, ref due, 0, IntPtr.Zero, IntPtr.Zero, false))
                    throw new Win32Exception(Marshal.GetLastWin32Error(), "SetWaitableTimer failed");
                if (WaitForSingleObject(highResTimer, 0xffffffff) != 0)
                    throw new Win32Exception(Marshal.GetLastWin32Error(), "waitable timer wait failed");
            }
            else if (remaining > frequency / 500)
                Thread.Sleep(1);
            else
                Thread.SpinWait(1000);
        }
    }

    private static void WaitMicroseconds(double microseconds)
    {
        if (microseconds <= 0) return;
        long ticks = (long)(microseconds * Stopwatch.Frequency / 1000000.0);
        long target = NowTicks() + Math.Max(1, ticks);
        while (NowTicks() < target) Thread.SpinWait(100);
    }

    public static unsafe int Main(string[] args)
    {
        try
        {
            Options o = Parse(args);
            WsaData ignored;
            int startup = WSAStartup(0x0202, out ignored);
            if (startup != 0) throw new Win32Exception(startup, "WSAStartup failed");
            IntPtr s = new IntPtr(INVALID_SOCKET);
            IntPtr[] packets = null;
            SharedFrameSource shared = null;
            StreamWriter timing = null;
            bool timerRequested = false;
            IntPtr highResTimer = IntPtr.Zero;
            int totalPackets = 0;
            long retries = 0;
            try
            {
                if (o.WaitMode == "high-res")
                {
                    // Explicit opt-in: never silently fall back to a different
                    // pacing implementation in a controlled comparison.
                    highResTimer = CreateWaitableTimerExW(IntPtr.Zero, null, 2, 0x00100002);
                    if (highResTimer == IntPtr.Zero)
                        throw new Win32Exception(Marshal.GetLastWin32Error(), "high-resolution waitable timer unavailable");
                    Console.WriteLine("NATIVE_WAIT mode=high-res flags=2");
                }
                if (o.TimerPeriodMs != 0)
                {
                    uint timerResult = timeBeginPeriod(o.TimerPeriodMs);
                    Console.WriteLine("NATIVE_TIMER period_ms={0} result={1}", o.TimerPeriodMs, timerResult);
                    if (timerResult != 0) throw new InvalidOperationException("process timer request failed");
                    timerRequested = true;
                }
                s = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP);
                if (s.ToInt64() == INVALID_SOCKET)
                    throw new Win32Exception(WSAGetLastError(), "socket failed");
                int sndbuf = o.SendBuffer;
                if (setsockopt(s, SOL_SOCKET, SO_SNDBUF, ref sndbuf, sizeof(int)) != 0)
                    throw new Win32Exception(WSAGetLastError(), "setsockopt(SO_SNDBUF) failed");
                SockAddrIn local = Address(o.BindIp, 0);
                if (bind(s, ref local, Marshal.SizeOf(typeof(SockAddrIn))) != 0)
                    throw new Win32Exception(WSAGetLastError(), "bind failed");
                SockAddrIn remote = Address(o.TargetIp, o.Port);
                if (connect(s, ref remote, Marshal.SizeOf(typeof(SockAddrIn))) != 0)
                    throw new Win32Exception(WSAGetLastError(), "connect failed");
                int actual = 0;
                int actualLen = sizeof(int);
                getsockopt(s, SOL_SOCKET, SO_SNDBUF, out actual, ref actualLen);

                int frameBytes = checked(o.Width * o.Height * 2);
                // A template is needed to allocate and initialize packet
                // headers.  In shared-memory mode the live frame is read
                // directly from the mapped slot below, avoiding an extra
                // 1.84-MB map -> managed-array copy on every frame.
                byte[] raw = new byte[frameBytes];
                Stream input = null;
                if (o.StdinFrames)
                    // The default console stream buffer is small.  A large
                    // BufferedStream is important here: the camera bridge
                    // writes 1.84-MB frames, not individual UDP packets.
                    input = new BufferedStream(Console.OpenStandardInput(), 1024 * 1024);
                else
                    raw = o.EpochPattern ? MakeEpochPattern(o.Width,o.Height) : MakeColorbar(o.Width, o.Height);
                if (o.SharedMemoryFrames)
                    shared = new SharedFrameSource(o.SharedName, raw.Length);
                packets = MakePackets(raw, o, out totalPackets);
                int packetBytes = o.Payload + CAM_HEADER_BYTES;
                Console.WriteLine("NATIVE_CAM0 protocol=CAM0 source={0} target={1}:{2} bind={3} geometry={4}x{5} fps={6} sendbuf_requested={7} sendbuf_actual={8} packet_gap_us={9} packets={10}",
                    o.EpochPattern ? "native-epoch-pattern" : (o.SharedMemoryFrames ? "shared-memory-rgb565" : (o.StdinFrames ? "stdin-rgb565" : "colorbar")), o.TargetIp, o.Port, o.BindIp, o.Width, o.Height, o.Fps.ToString("0.###", CultureInfo.InvariantCulture), o.SendBuffer, actual, o.PacketGapUs.ToString("0.###", CultureInfo.InvariantCulture), totalPackets);
                Console.WriteLine("NATIVE_WIRE_PACER packet_start_period_us={0}",o.PacketPeriodUs.ToString("0.###",CultureInfo.InvariantCulture));
                Stopwatch wall = Stopwatch.StartNew();
                long start = NowTicks();
                long sentDatagrams = 0;
                int completedFrames = 0;
                long firstFrameSent = 0;
                long previousSendDone = 0;
                if (!String.IsNullOrEmpty(o.FrameTimingLog))
                {
                    // Never overwrite evidence from an earlier run.
                    timing = new StreamWriter(new FileStream(o.FrameTimingLog, FileMode.CreateNew, FileAccess.Write));
                    timing.WriteLine("frame,send_start_s,send_end_s,send_ms,idle_since_previous_ms,next_wait_target_s");
                }
                Console.WriteLine("NATIVE_FRAME_GUARD frame_idle_us={0} timing_log={1}",
                    o.FrameIdleUs.ToString("0.###", CultureInfo.InvariantCulture), o.FrameTimingLog);
                for (int frame = 0; o.Frames == 0 || frame < o.Frames; ++frame)
                {
                    long frameStart = NowTicks();
                    long inputDone = frameStart;
                    long copyDone = frameStart;
                    int sharedSlot = -1;
                    if (o.SharedMemoryFrames)
                    {
                        byte* sharedSource = shared.AcquireFrame(out sharedSlot);
                        try
                        {
                            UpdatePacketPayloads(sharedSource, packets, frameBytes, o, totalPackets);
                        }
                        finally
                        {
                            shared.ReleasePointer();
                            shared.Release(sharedSlot);
                        }
                        inputDone = NowTicks();
                        copyDone = inputDone;
                    }
                    if (o.StdinFrames)
                    {
                        if (!ReadExact(input, raw)) break;
                        inputDone = NowTicks();
                        UpdatePacketPayloads(raw, packets, o, totalPackets);
                        copyDone = NowTicks();
                    }
                    if(o.EpochPattern) MarkEpochFrame(packets[0],o,(uint)frame);
                    long nextPacketStart=NowTicks();
                    long packetPeriodTicks=(long)Math.Ceiling(o.PacketPeriodUs*Stopwatch.Frequency/1000000.0);
                    for (int packet = 0; packet < totalPackets; ++packet)
                    {
                        IntPtr header = packets[packet];
                        // Frame ID is bytes 4..7 of each CAM0 header.  Write
                        // it through one unmanaged pointer instead of four
                        // Marshal calls per packet.
                        byte* headerBytes = (byte*)header.ToPointer();
                        headerBytes[4] = (byte)((uint)frame >> 24);
                        headerBytes[5] = (byte)((uint)frame >> 16);
                        headerBytes[6] = (byte)((uint)frame >> 8);
                        headerBytes[7] = (byte)frame;
                        int payloadLength = Math.Min(o.Payload, raw.Length - packet * o.Payload);
                        int length = o.StdinFrames ? CAM_HEADER_BYTES + payloadLength
                            : (packet == totalPackets - 1 ? CAM_HEADER_BYTES + payloadLength : packetBytes);
                        int sent;
                        if(packetPeriodTicks>0) {
                            // Start-to-start wire budget, not a debug sleep added
                            // after send(). Never catch up with several late packets.
                            while(NowTicks()<nextPacketStart) Thread.SpinWait(4);
                            long scheduledStart=nextPacketStart;
                            nextPacketStart=scheduledStart+packetPeriodTicks;
                            // Do not accumulate an extra period after a successful send.
                            // If the host is late, abandon the missed slot rather than
                            // emitting a catch-up burst into the FPGA RX path.
                            if(nextPacketStart<=NowTicks()) nextPacketStart=NowTicks()+packetPeriodTicks;
                        }
                        sent = SendPacket(s, header, length, ref retries);
                        if (sent != length) throw new InvalidOperationException("short UDP datagram send");
                        ++sentDatagrams;
                        if (packet + 1 < totalPackets) WaitMicroseconds(o.PacketGapUs);
                    }
                    long sendDone = NowTicks();
                    if (frame == 0)
                        firstFrameSent = sendDone;
                    if (frame == 0 || ((frame + 1) % 10) == 0)
                        Console.WriteLine("frame={0} bytes={1} packets={2}", frame, raw.Length, totalPackets);
                    long target = start + (long)((frame + 1) * Stopwatch.Frequency / o.Fps);
                    long guardTarget = sendDone + (long)Math.Ceiling(o.FrameIdleUs * Stopwatch.Frequency / 1000000.0);
                    target = Math.Max(target, guardTarget);
                    if (timing != null)
                    {
                        timing.WriteLine(String.Format(CultureInfo.InvariantCulture,
                            "{0},{1:F9},{2:F9},{3:F6},{4:F6},{5:F9}", frame,
                            (copyDone - start) / (double)Stopwatch.Frequency,
                            (sendDone - start) / (double)Stopwatch.Frequency,
                            (sendDone - copyDone) * 1000.0 / Stopwatch.Frequency,
                            previousSendDone == 0 ? -1.0 : (copyDone - previousSendDone) * 1000.0 / Stopwatch.Frequency,
                            (target - start) / (double)Stopwatch.Frequency));
                    }
                    previousSendDone = sendDone;
                    WaitUntil(target, highResTimer);
                    completedFrames = frame + 1;
                    if (o.DebugTiming && (frame < 3 || ((frame + 1) % 10) == 0))
                    {
                        double toMs = (inputDone - frameStart) * 1000.0 / Stopwatch.Frequency;
                        double copyMs = (copyDone - inputDone) * 1000.0 / Stopwatch.Frequency;
                        double sendMs = (sendDone - copyDone) * 1000.0 / Stopwatch.Frequency;
                        Console.WriteLine("NATIVE_TIMING frame={0} input_ms={1:0.00} copy_ms={2:0.00} send_ms={3:0.00}",
                            frame + 1, toMs, copyMs, sendMs);
                    }
                }
                wall.Stop();
                double seconds = wall.Elapsed.TotalSeconds;
                double steadySeconds = firstFrameSent == 0 ? 0.0 :
                    (NowTicks() - firstFrameSent) / (double)Stopwatch.Frequency;
                double steadyFps = completedFrames <= 1 || steadySeconds <= 0.0 ? 0.0 :
                    (completedFrames - 1) / steadySeconds;
                Console.WriteLine("DONE frames={0} elapsed_s={1:0.000} actual_fps={2:0.000} steady_fps={3:0.000} datagrams={4} wsae_nobufs_retries={5}",
                    completedFrames, seconds, completedFrames == 0 ? 0.0 : completedFrames / seconds,
                    steadyFps, sentDatagrams, retries);
                return 0;
            }
            finally
            {
                if (packets != null)
                    for (int i = 0; i < packets.Length; ++i)
                        if (packets[i] != IntPtr.Zero) Marshal.FreeHGlobal(packets[i]);
                if (shared != null) shared.Dispose();
                if (timing != null) timing.Dispose();
                if (s.ToInt64() != INVALID_SOCKET) closesocket(s);
                WSACleanup();
                if (timerRequested) timeEndPeriod(o.TimerPeriodMs);
                if (highResTimer != IntPtr.Zero) CloseHandle(highResTimer);
            }
        }
        catch (Exception ex)
        {
            Console.Error.WriteLine("ERROR " + ex.Message);
            return 1;
        }
    }
}
