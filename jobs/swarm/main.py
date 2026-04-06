import math
import matplotlib
import matplotlib.pyplot as plt
import matplotlib.animation as animation
import numpy as np
import mlx.core as mx


N = 10000
W, H = 120.0, 80.0
DT = 0.15
FRAMES = 1000
FPS = 30
MAX_SPEED = 10.0
K_NEIGHBORS = 128

world = mx.distributed.init()
rank = world.rank()
size = world.size()

all_pos = mx.random.uniform(shape=(N, 2)) * mx.array([W, H])
all_vel = (mx.random.uniform(shape=(N, 2)) - 0.5)

mx.eval(all_pos, all_vel)

n_local = N // size + (1 if rank < N % size else 0)
lo = rank * (N // size) + min(rank, N % size)
pos = all_pos[lo : lo + n_local]
vel = all_vel[lo : lo + n_local]

def norm2(x, axis=-1, keepdims=False):
    return mx.sqrt((x * x).sum(axis=axis, keepdims=keepdims) + 1e-12)

def leader_pos(t):
    cx, cy = W / 2, H / 2
    f = 0.005
    return (
        cx + W * 0.25 * math.sin(2 * math.pi * f * t) + 8 * math.sin(0.015 * t),
        cy + H * 0.20 * math.cos(2 * math.pi * f * t * 1.3) + 6 * math.sin(0.011 * t),
    )

def step(pos, vel, all_p, all_v, ldr):
    n_local = pos.shape[0]
    diff = mx.expand_dims(all_p, 0) - mx.expand_dims(pos, 1)
    dist = norm2(diff, axis=2)
    neg_dist = -dist
    knn_idx = mx.argpartition(neg_dist, kth=K_NEIGHBORS, axis=1)[:, :K_NEIGHBORS]
    knn_idx_flat = knn_idx.reshape(-1)
    row_idx = mx.repeat(mx.arange(n_local), K_NEIGHBORS)
    rel_pos = diff[row_idx, knn_idx_flat].reshape(n_local, K_NEIGHBORS, 2)
    knn_dist = dist[row_idx, knn_idx_flat].reshape(n_local, K_NEIGHBORS, 1)
    to_leader = mx.expand_dims(ldr, 0) - pos
    force = 0
    close_mask = (knn_dist < 3.0).astype(mx.float32)
    repulse = -(rel_pos / (knn_dist + 1e-6)) * close_mask
    force = force + 1.5 * repulse.sum(axis=1)
    ld = norm2(to_leader, axis=1, keepdims=True)
    force = force + 1.5 * to_leader / (ld + 1e-6)
    force = force + mx.random.normal(pos.shape) * 0.3
    vel = vel + force * DT
    sp = norm2(vel, axis=1, keepdims=True)
    vel = mx.where(sp > MAX_SPEED, vel / sp * MAX_SPEED, vel)
    pos = mx.clip(pos + vel * DT, a_min=mx.array([0.0, 0.0]), a_max=mx.array([W, H]))
    return pos, vel

all_pos_frames, all_ldr = [], []

for f in range(FRAMES):
    lx, ly = leader_pos(f)
    ldr = mx.array([lx, ly])
    all_p = mx.distributed.all_gather(pos)
    all_v = mx.distributed.all_gather(vel)
    pos, vel = step(pos, vel, all_p, all_v, ldr)
    mx.eval(pos, vel)
    gathered = mx.distributed.all_gather(pos)
    mx.eval(gathered)
    if rank == 0:
        all_pos_frames.append(np.array(gathered))
        all_ldr.append((lx, ly))
    if (f + 1) % 20 == 0:
        print(f"frame {f+1}/{FRAMES}")

if rank == 0:
    print("rendering")
    fig, ax = plt.subplots(figsize=(12, 8), dpi=100)
    ax.set_xlim(0, W)
    ax.set_ylim(0, H)
    ax.set_aspect("equal")
    ax.axis("off")
    bs = ax.scatter([], [], s=6, c="black")
    ls = ax.scatter([], [], s=120, c="red")
    def anim(i):
        bs.set_offsets(all_pos_frames[i])
        ls.set_offsets([all_ldr[i]])
        return bs, ls
    animation.FuncAnimation(fig, anim, frames=FRAMES, blit=True).save(
        "/Users/cse498/Documents/apple/jobs/swarm/boid_sim.mp4", writer="ffmpeg", fps=FPS
    )
    print("saved boid_sim.mp4")
