import mlx.core as mx
import mlx.nn as nn
import mlx.optimizers as optim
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

# for the test images (1, 8, 5, 5)
labels = [1, 8, 5, 5]

NUM_EPOCHS = 5


def add_noise(params, scale=0.1):
    if isinstance(params, mx.array):
        return params + scale * mx.random.normal(params.shape)
    elif isinstance(params, dict):
        return {k: add_noise(v, scale) for k, v in params.items()}
    elif isinstance(params, list):
        return [add_noise(v, scale) for v in params]
    return params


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


def loss_fn(model, x, y):
    logits = model(x)
    return mx.mean(nn.losses.cross_entropy(logits, y))


def main():
    group      = mx.distributed.init(backend="ring")
    rank       = group.rank()
    world_size = group.size()
    batch_size = len(image_paths)

    print(f"Rank {rank}/{world_size}: Starting 3-node LeNet-5 distributed training")

    if world_size != 3:
        if rank == 0:
            print(f"ERROR: This script requires exactly 3 nodes, got {world_size}")
        return

    # rank 0: conv layer 1
    if rank == 0:
        model = LeNet5Conv1()
        model.load_weights(f"{model_folder}conv1_weights.safetensors")

        # randomize weights slightly to reduce initial accuracy and show training improvement
        model.update(add_noise(model.parameters()))
        mx.eval(model.parameters())

        optimizer = optim.SGD(learning_rate=0.01)

        input_data = load_and_preprocess_images(image_paths)
        print(f"Rank 0: Loaded {batch_size} training images")

        for epoch in range(NUM_EPOCHS):
            t0 = time.time()

            # forward pass
            output = model(input_data)
            mx.eval(output)

            # send activations to rank 1
            mx.eval(mx.distributed.send(output, 1, group=group))

            # receive gradients back from rank 1
            grad_shape = list(output.shape)
            grads_received = mx.distributed.recv(grad_shape, mx.float32, 1, group=group)
            mx.eval(grads_received)

            # backward pass using received gradients
            def rank0_loss(m):
                return mx.sum(m(input_data) * grads_received)

            loss_and_grad_fn = nn.value_and_grad(model, rank0_loss)
            _, grads = loss_and_grad_fn(model)
            optimizer.update(model, grads)
            mx.eval(model.parameters())

            print(f"  Epoch {epoch+1}/{NUM_EPOCHS} — Rank 0 done ({time.time()-t0:.3f}s)")

        # receive final logits from rank 2
        final_logits = mx.distributed.recv([batch_size, 10], mx.float32, 2, group=group)
        mx.eval(final_logits)

        final_predictions = mx.argmax(final_logits, axis=1)
        final_probabilities = mx.softmax(final_logits, axis=1)
        final_confidences = mx.max(final_probabilities, axis=1)
        mx.eval(final_predictions, final_confidences)

        print("\n  Final Predictions:")
        for i in range(batch_size):
            pred_int = int(final_predictions[i])
            conf_float = float(final_confidences[i])
            correct = "✓" if pred_int == labels[i] else "✗"
            print(f"    Image {i}: Class {pred_int} (confidence {conf_float:.2%}) {correct} (label: {labels[i]})")

        print("Rank 0: Training complete")

    # rank 1: conv layer 2
    elif rank == 1:
        model = LeNet5Conv2()
        model.load_weights(f"{model_folder}conv2_weights.safetensors")

        # randomize weights slightly to reduce initial accuracy and show training improvement
        model.update(add_noise(model.parameters()))
        mx.eval(model.parameters())

        optimizer = optim.SGD(learning_rate=0.01)

        for epoch in range(NUM_EPOCHS):
            t0 = time.time()

            # receive activations from rank 0
            received = mx.distributed.recv([batch_size, 14, 14, 6], mx.float32, 0, group=group)
            mx.eval(received)

            # forward pass
            output = model(received)
            mx.eval(output)

            # send activations to rank 2
            mx.eval(mx.distributed.send(output, 2, group=group))

            # receive gradients from rank 2
            grad_shape = list(output.shape)
            grads_received = mx.distributed.recv(grad_shape, mx.float32, 2, group=group)
            mx.eval(grads_received)

            # backward pass
            def rank1_loss(m):
                return mx.sum(m(received) * grads_received)

            loss_and_grad_fn = nn.value_and_grad(model, rank1_loss)
            _, grads = loss_and_grad_fn(model)
            optimizer.update(model, grads)
            mx.eval(model.parameters())

            # send gradients back to rank 0
            input_grads = mx.grad(lambda x: mx.sum(model(x) * grads_received))(received)
            mx.eval(input_grads)
            mx.eval(mx.distributed.send(input_grads, 0, group=group))

            print(f"  Epoch {epoch+1}/{NUM_EPOCHS} — Rank 1 done ({time.time()-t0:.3f}s)")

        print("Rank 1: Training complete")

    # rank 2: fully connected layers
    elif rank == 2:
        model = LeNet5FC()
        model.load_weights(f"{model_folder}fc_weights.safetensors")

        # randomize weights slightly to reduce initial accuracy and show training improvement
        model.update(add_noise(model.parameters()))
        mx.eval(model.parameters())

        optimizer = optim.SGD(learning_rate=0.01)
        targets = mx.array(labels)

        final_logits = None

        for epoch in range(NUM_EPOCHS):
            t0 = time.time()

            # receive activations from rank 1
            received = mx.distributed.recv([batch_size, 5, 5, 16], mx.float32, 1, group=group)
            mx.eval(received)

            # forward + loss
            def forward_loss(m):
                return mx.mean(nn.losses.cross_entropy(m(received), targets))

            loss, grads = nn.value_and_grad(model, forward_loss)(model)

            mx.eval(loss)
            optimizer.update(model, grads)
            mx.eval(model.parameters())

            # compute input gradients to send back to rank 1
            input_grads = mx.grad(lambda x: mx.mean(
                nn.losses.cross_entropy(model(x), targets)
            ))(received)
            mx.eval(input_grads)
            mx.eval(mx.distributed.send(input_grads, 1, group=group))

            # compute predictions each epoch
            logits = model(received)
            probabilities = mx.softmax(logits, axis=1)
            predictions = mx.argmax(logits, axis=1)
            confidences = mx.max(probabilities, axis=1)
            mx.eval(logits, predictions, confidences)

            print(f"  Epoch {epoch+1}/{NUM_EPOCHS} — Loss: {float(loss):.4f} ({time.time()-t0:.3f}s)")

            # save final epoch logits to send to rank 0
            if epoch == NUM_EPOCHS - 1:
                final_logits = logits.astype(mx.float32)
                mx.eval(final_logits)

        # send final logits to rank 0
        mx.eval(mx.distributed.send(final_logits, 0, group=group))

        print("Rank 2: Training complete")

    # sync
    print(f"Rank {rank}: Synchronizing...")
    mx.eval(mx.distributed.all_sum(mx.array([1.0]), group=group))

    if rank == 0:
        print("--- 3-Node LeNet-5 Distributed Training Complete ---")
    print(f"Rank {rank}: Done")


if __name__ == "__main__":
    main()