# Parq's app sounds next to its tap (900 + 1900 Hz, 45 ms, fast decay): back (falling pair), move (soft tick),
# tab (short rise). 22050 Hz mono 16 bit.
import numpy as np, wave, sys
R = 22050
def tone(f0, f1, ms, peak, decay):
    n = int(R * ms / 1000); t = np.arange(n) / R
    f = np.linspace(f0, f1, n); ph = 2 * np.pi * np.cumsum(f) / R
    s = np.sin(ph) + 0.55 * np.sin(2.1 * ph)
    env = np.exp(-t / decay) * np.minimum(1, t / 0.002)
    return s * env / 1.55 * peak
def save(name, a):
    a = np.concatenate([a, np.zeros(int(R * 0.01))])
    w = wave.open(f'{sys.argv[1]}/vise_parq_{name}.wav', 'wb'); w.setnchannels(1); w.setsampwidth(2); w.setframerate(R)
    w.writeframes(np.clip(a, -32767, 32767).astype('<i2').tobytes()); w.close()
gap = np.zeros(int(R * 0.035))
save('back', np.concatenate([tone(1250, 1200, 40, 6200, 0.010), gap[:int(R*0.005)], tone(820, 780, 60, 6200, 0.014)]))
save('move', tone(1700, 1700, 25, 2600, 0.005))
save('tab', tone(700, 1150, 70, 5200, 0.020))
