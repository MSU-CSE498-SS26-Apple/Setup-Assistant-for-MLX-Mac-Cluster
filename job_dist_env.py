import os
import time
import socket
import mlx.core as mx
from mlx.core import distributed as dist


rank = int(os.environ["MLX_RANK"])
world = int(os.environ["MLX_WORLD_SIZE"])
master = os.environ["MLX_MASTER_ADDR"]
port = os.environ["MLX_MASTER_PORT"]

print(f"[MLX] Rank {rank}/{world}")
print(f"[MLX] Master: {master} Port: {port}")
print(f"[MLX] Hostname: {socket.gethostname()}")
print(f"[MLX] Resolved: {socket.gethostbyname(socket.gethostname())}")

# just call init()
dist.init()

print("[MLX] Distributed initialized")


x = mx.ones((4,), dtype=mx.float32) * float(rank + 1)
mx.eval(x)
print(f"[MLX] Rank {rank} local:", x.tolist())

y = dist.all_sum(x)
mx.eval(y)
print(f"[MLX] Rank {rank} after all_sum:", y.tolist())

time.sleep(3)
print("[MLX] Done.")
