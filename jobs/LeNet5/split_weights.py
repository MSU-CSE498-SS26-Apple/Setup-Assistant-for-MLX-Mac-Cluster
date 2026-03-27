from safetensors import safe_open
from safetensors.numpy import save_file
 
model_folder = "lenet_weights/"
 
conv1 = {}
conv2 = {}
 
with safe_open(f"{model_folder}conv_weights.safetensors", framework="numpy") as f:
    for k in f.keys():
        if k.startswith("conv1"):
            conv1[k] = f.get_tensor(k)
        elif k.startswith("conv2"):
            conv2[k] = f.get_tensor(k)
 
save_file(conv1, f"{model_folder}conv1_weights.safetensors")
save_file(conv2, f"{model_folder}conv2_weights.safetensors")
 
print("Created lenet_weights/conv1_weights.safetensors")
print("Created lenet_weights/conv2_weights.safetensors")
print("Done — ready to run the 3-node script.")