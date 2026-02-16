# job_local.py
import time
import mlx.core as mx

def main():
    print("[local] starting")
    x = mx.arange(10, dtype=mx.float32)
    y = x * x + 3
    mx.eval(y)
    print("[local] y:", y.tolist())
    time.sleep(0.2)
    print("[local] finished ")

if __name__ == "__main__":
    main()