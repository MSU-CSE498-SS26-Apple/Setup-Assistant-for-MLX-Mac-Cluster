import mlx.core as mx
import mlx.nn as nn
import time
from PIL import Image
import numpy as np

images_folder = "test_images/"
model_folder  = "lenet_weights/"

image_paths = [
    f"{images_folder}test_one.png",
    f"{images_folder}test_eight.png",
    f"{images_folder}test_five1.png",
    f"{images_folder}test_five2.png",
]


class LeNet5Conv1(nn.Module):
    def __init__(self):
        super().__init__()
        self.conv1 = nn.Conv2d(1, 6, kernel_size=5, stride=1)
        self.pool  = nn.MaxPool2d(kernel_size=2, stride=2)

    def __call__(self, x):
        return self.pool(nn.relu(self.conv1(x)))


class LeNet5Conv2(nn.Module):
    def __init__(self):
        super().__init__()
        self.conv2 = nn.Conv2d(6, 16, kernel_size=5, stride=1)
        self.pool  = nn.MaxPool2d(kernel_size=2, stride=2)

    def __call__(self, x):
        return self.pool(nn.relu(self.conv2(x)))


class LeNet5FC(nn.Module):
    def __init__(self):
        super().__init__()
        self.fc1 = nn.Linear(400, 120)
        self.fc2 = nn.Linear(120, 84)
        self.fc3 = nn.Linear(84, 10)

    def __call__(self, x):
        batch_size = x.shape[0]
        x = mx.reshape(x, (batch_size, -1))
        x = nn.relu(self.fc1(x))
        x = nn.relu(self.fc2(x))
        return self.fc3(x)


def load_and_preprocess_images(paths):
    images = []
    for path in paths:
        img = Image.open(path).convert("L")
        arr = np.array(img, dtype=np.float32) / 255.0
        arr = np.pad(arr, ((2, 2), (2, 2)), mode="constant", constant_values=0)
        images.append(arr)
    batch = np.expand_dims(np.stack(images, axis=0), axis=-1)
    return mx.array(batch)


def main():
    group      = mx.distributed.init(backend="ring")
    rank       = group.rank()
    world_size = group.size()
    batch_size = len(image_paths)

    print(f"Rank {rank}/{world_size}: Starting 3-node LeNet-5 distributed inference")

    if world_size != 3:
        if rank == 0:
            print(f"ERROR: This script requires exactly 3 nodes, got {world_size}")
        return

    # rank 0: conv layer
    if rank == 0:
        print("--- Rank 0: Conv Layer 1 ---")
        input_data = load_and_preprocess_images(image_paths)
        print(f"  Input shape: {input_data.shape}")

        model = LeNet5Conv1()
        model.load_weights(f"{model_folder}conv1_weights.safetensors")

        t0     = time.time()
        output = model(input_data)
        mx.eval(output)
        print(f"  Output shape: {output.shape}  ({time.time()-t0:.4f}s)")
        print("  Sending to Rank 1...")

        mx.eval(mx.distributed.send(output, 1, group=group))
        print("  Sent.")

        # receive final logits from rank 2
        final_logits = mx.distributed.recv([batch_size, 10], mx.float32, 2, group=group)
        mx.eval(final_logits)

        final_predictions = mx.argmax(final_logits, axis=1)
        final_probabilities = mx.softmax(final_logits, axis=1)
        final_confidences = mx.max(final_probabilities, axis=1)
        mx.eval(final_predictions, final_confidences)

        print("\n  Predictions:")
        for i in range(batch_size):
            print(f"    Image {i}: Class {int(final_predictions[i])} — confidence {float(final_confidences[i]):.2%}")

    # rank 1: conv layer 2
    elif rank == 1:
        print("--- Rank 1: Conv Layer 2 ---")
        model = LeNet5Conv2()
        model.load_weights(f"{model_folder}conv2_weights.safetensors")

        print("  Waiting for features from Rank 0...")
        received = mx.distributed.recv([batch_size, 14, 14, 6], mx.float32, 0, group=group)
        mx.eval(received)
        print(f"  Received shape: {received.shape}")

        t0     = time.time()
        output = model(received)
        mx.eval(output)
        print(f"  Output shape: {output.shape}  ({time.time()-t0:.4f}s)")
        print("  Sending to Rank 2...")

        mx.eval(mx.distributed.send(output, 2, group=group))
        print("  Sent.")

    # rank 2: fully connected layers
    elif rank == 2:
        print("--- Rank 2: Fully Connected Layers ---")
        model = LeNet5FC()
        model.load_weights(f"{model_folder}fc_weights.safetensors")

        print("  Waiting for features from Rank 1...")
        received = mx.distributed.recv([batch_size, 5, 5, 16], mx.float32, 1, group=group)
        mx.eval(received)
        print(f"  Received shape: {received.shape}")

        t0     = time.time()
        output = model(received)
        mx.eval(output)
        print(f"  Output shape: {output.shape}  ({time.time()-t0:.4f}s)")

        final_logits = output.astype(mx.float32)
        mx.eval(final_logits)
        mx.eval(mx.distributed.send(final_logits, 0, group=group))

    # sync
    print(f"Rank {rank}: Synchronizing...")
    mx.eval(mx.distributed.all_sum(mx.array([1.0]), group=group))

    if rank == 0:
        print("--- 3-Node LeNet-5 Distributed Inference Complete ---")
    print(f"Rank {rank}: Done")


if __name__ == "__main__":
    main()
