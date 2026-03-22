import mlx.core as mx

world = mx.distributed.init(backend="ring")

print("Rank:", world.rank())
print("World size:", world.size())

x = mx.array([float(world.rank())], dtype=mx.float32)

print("Before all-sum:", x)

x = mx.distributed.all_sum(x)

print("After all-sum:", x)

print("END")
