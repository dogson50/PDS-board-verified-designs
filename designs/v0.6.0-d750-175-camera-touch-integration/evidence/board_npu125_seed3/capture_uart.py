import serial, time, pathlib
out=pathlib.Path(__file__).with_name('uart_after_program.bin')
with serial.Serial('COM7',921600,timeout=0.05) as s:
    s.dtr=False; s.rts=False
    end=time.monotonic()+20
    data=bytearray()
    while time.monotonic()<end:
        n=s.in_waiting
        data.extend(s.read(n or 1))
out.write_bytes(data)
print('bytes',len(data))
print(data.decode('utf-8','replace'))
