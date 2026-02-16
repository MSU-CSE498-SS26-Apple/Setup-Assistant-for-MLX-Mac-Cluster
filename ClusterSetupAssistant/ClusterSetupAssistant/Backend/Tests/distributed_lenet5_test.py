import mlx.core as mx
import mlx.nn as nn
import time
from PIL import Image
import numpy as np

images_folder = "test_images/"
model_folder = "lenet_weights/"

# Lil easter egg
image_paths = [
    f"{images_folder}test_one.png",
    f"{images_folder}test_eight.png",
    f"{images_folder}test_five1.png",
    f"{images_folder}test_five2.png"
]

class LeNet5FirstLayers(nn.Module):
    """ Just the first two convolutional layers of LeNet 5 """
    def __init__(self):
        super().__init__()
        self.conv1 = nn.Conv2d(1, 6, kernel_size=5, stride=1)
        self.conv2 = nn.Conv2d(6, 16, kernel_size=5, stride=1)
        self.pool = nn.MaxPool2d(kernel_size=2, stride=2)
    
    def __call__(self, x):
        x = self.conv1(x)
        x = nn.relu(x)
        x = self.pool(x)
        x = self.conv2(x)
        x = nn.relu(x)
        x = self.pool(x)
        return x

class LeNet5LastLayers(nn.Module):
    """Just the last three fully connected layers of LeNet 5"""
    def __init__(self):
        super().__init__()
        self.fc1 = nn.Linear(400, 120)
        self.fc2 = nn.Linear(120, 84)
        self.fc3 = nn.Linear(84, 10)
    
    def __call__(self, x):
        batch_size = x.shape[0]
        x = mx.reshape(x, (batch_size, -1))
        x = self.fc1(x)
        x = nn.relu(x)
        x = self.fc2(x)
        x = nn.relu(x)
        x = self.fc3(x)
        return x

def load_and_preprocess_images(image_paths):
    images = []
    for path in image_paths:
        img = Image.open(path).convert('L') # makes it grey scale
        
        img_array = np.array(img, dtype=np.float32) / 255.0
        
        # Pad 28×28 to 32×32 bc the model that I found has 32x32 input
        img_array = np.pad(img_array, ((2, 2), (2, 2)), mode='constant', constant_values=0)
        
        images.append(img_array)
    
    batch = np.stack(images, axis=0)
    batch = np.expand_dims(batch, axis=-1)
    return mx.array(batch)

def main():
    group = mx.distributed.init(backend="ring")
    rank = group.rank()
    world_size = group.size()

    print(f"Rank {rank}/{world_size}: Starting LeNet-5 inference")

    if world_size != 2:
        if rank == 0:
            print(f"ERROR: This test requires exactly 2 nodes, got {world_size}")
        return

    # Load actual images only for first machine
    if rank == 0:
        input_data = load_and_preprocess_images(image_paths)
        batch_size = input_data.shape[0]
        print(f"Rank 0: Loaded {batch_size} images")

    else:
        batch_size = len(image_paths)

    if rank == 0:
        print("--- Rank 0: Running Convolutional Layers ---")
        model = LeNet5FirstLayers()
        model.load_weights(f"{model_folder}conv_weights.safetensors")
        
        start_time = time.time()
        output = model(input_data)
        mx.eval(output)
        conv_time = time.time() - start_time
        
        print(f"Rank 0: Input shape: {input_data.shape}")
        print(f"Rank 0: Output shape after conv layers: {output.shape}")
        print(f"Rank 0: Conv layers time: {conv_time:.4f}s")
        print("Rank 0: Sending intermediate features to Rank 1...")
        
        # Send and make sure it completes
        send_result = mx.distributed.send(output, 1, group=group)
        mx.eval(send_result)
        print(f"Rank 0: Data sent successfully")

    elif rank == 1:
        print("--- Rank 1: Running Fully Connected Layers ---")
        model = LeNet5LastLayers()
        model.load_weights(f"{model_folder}fc_weights.safetensors")
        
        print("Rank 1: Waiting to receive features from Rank 0")
        received = mx.distributed.recv([batch_size, 5, 5, 16], mx.float32, 0, group=group)
        mx.eval(received)
        
        print(f"Rank 1: Received features with shape: {received.shape}")
        
        start_time = time.time()
        output = model(received)
        mx.eval(output)
        fc_time = time.time() - start_time
        
        print(f"Rank 1: Final output shape: {output.shape}")
        print(f"Rank 1: Fully connected layers time: {fc_time:.4f}s")
        
        predictions = mx.argmax(output, axis=1)
        print(f"Rank 1: Predicted classes: {predictions}")
        print("Rank 1: Sample output for first image:")
        print(output[0])


        probabilities = mx.softmax(output, axis=1)
        confidences = mx.max(probabilities, axis=1)

        print("Rank 1: Predictions with confidence:")
        for i, (pred, conf) in enumerate(zip(predictions, confidences)):
            print(f"Image {i}: Class {pred} (confidence: {conf:.2%})")

    # Synchronize ranks
    print(f"Rank {rank}: Synchronizing...")
    sync = mx.distributed.all_sum(mx.array([1.0]), group=group)
    mx.eval(sync)

    if rank == 0:
        print("--- LeNet-5 Distributed Inference Complete ---")
    
    print(f"Rank {rank}: Done")

if __name__ == "__main__":
    main()
