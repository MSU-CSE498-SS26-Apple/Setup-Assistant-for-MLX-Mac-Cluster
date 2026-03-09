

This runs inference on a LeNet 5 models trained on the MNIST dataset
Distributes the computations between two machines/processes

To run this test use:

`./venv/bin/mlx.launch -n 2 --hostfile hosts.json distributed_lenet5_test.py`
NOTE: MACOS PERMISSIONS DONT ALLOW YOU TO RUN THIS COMMAND INSIDE PROTECTED FOLDERS. MOVE IT TO `~/` JUST IN CASE

Out of the box it will initialize the process in the same machine and use MLX distributed to communite between them

Make sure you have the dependencies in `requirement.txt` installed

````
python -m venv venv
source venv/bin/activate
pip install -r requirements.txt```
````
