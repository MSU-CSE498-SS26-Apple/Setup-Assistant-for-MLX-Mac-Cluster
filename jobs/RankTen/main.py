
import mlx.core as mx

# init distributed
world = mx.distributed.init(backend="ring")

rank = world.rank()
world_size = world.size()

print("Rank:", rank)
print("World size:", world_size)

# give each rank a large number that is unique
value = (rank + 1) * 10.0

x = mx.array([value], dtype=mx.float32)

print("Before all-sum:", x)

x = mx.distributed.all_sum(x)

print("After all-sum:", x)

# expected sum!!!!!!!!!
expected = sum((r + 1) * 10.0 for r in range(world_size))

print("Expected:", expected)

if float(x.item()) == expected:
    print(" all_sum correct")
else:
    print(" all_sum incorrect")

print("END")
