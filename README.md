# Setup Assistant for MLX Mac Cluster

Setup Assistant for MLX Mac Cluster is a macOS application that simplifies the process of discovering, visualizing, and launching distributed MLX workloads across multiple Mac devices. It is designed to make small-scale distributed computing more accessible for demos, experimentation, and educational use.

The app automatically detects nearby Macs participating in the cluster, builds a live topology graph based on connectivity, and provides a guided workflow for launching Python-based MLX jobs across connected devices.

---

## Authors

- Anika Balakrishnan
- Constance Chen
- Marco Antonio de Oliveira Batista
- Paul Lin
- Amelia Marine
- Madhur Varshney

---

## Overview

Distributed computing can be difficult to demonstrate in a simple and visual way, especially when setup requires manual configuration across multiple machines. Setup Assistant addresses this by combining device discovery, topology visualization, environment validation, and distributed job launching into one interface.

This project is especially useful for:
- teaching distributed systems concepts
- demonstrating MLX workloads across multiple Macs
- simplifying multi-device experimentation
- visualizing cluster changes in real time

---

## Features

### Device Discovery
- Automatically discovers available Macs on the local network
- Displays useful device metadata, such as:
  - device name
  - hostname
  - model
  - chip
  - unified memory
  - macOS version
  - Thunderbolt information

### Live Topology Visualization
- Builds a graph of the connected cluster
- Detects device links and updates the graph dynamically
- Reflects connection changes when cables are disconnected or reconnected
- Supports topology states such as:
  - `Ring Topology Detected`
  - `Connection Interrupted`
  - `No Thunderbolt Connections Detected`
  - `Single-Device Mode`

### Cluster Coordination
- Establishes a cluster leader
- Shares cluster and peer state across devices
- Keeps participating nodes synchronized during setup and launch

### Python and MLX Validation
- Checks whether Python is installed on participating devices
- Verifies that the MLX package is available before launch
- Shows environment issues in the UI before execution begins

### Distributed Job Launching
- Uploads and launches Python scripts across multiple Macs
- Opens a terminal window to display MLX launch progress
- Supports distributed execution workflows for demos and experiments

---

## Motivation

This project was created to make distributed computing on Macs easier to demonstrate and understand. Rather than manually configuring multiple devices one by one, Setup Assistant gives users a visual and guided experience for building a small cluster.

For educators, it helps turn distributed systems concepts into something interactive and visible. For developers, it reduces setup friction when experimenting with MLX across multiple Apple Silicon devices.

---

## Tech Stack

- Swift
- SwiftUI
- Network.framework
- Bonjour / ZeroConf service discovery
- AppleScript / Terminal automation
- Python
- MLX

---

## System Requirements

### Hardware
- Two or more Macs with Apple silicon recommended (M1-M5)
- Thunderbolt support for inter-device topology demos

### Software
- macOS
- Python 3 installed
- MLX installed in the active Python environment

---

## Installation

To use Setup Assistant, each participating Mac should have Python 3 and MLX installed.  

To build the app from the source code, refer to the following steps:

### Running from Source

### 1. Clone the repository

```bash
git clone <your-repo-url>
cd <your-repo-name>
```
> Note: Replace placeholder repo URL and name when the public GitHub repo is created

### 2. Open the project in Xcode
Open the project file in Xcode.

### 3. Build and run
Build the app and run it on each Mac that should participate in the cluster.

---

## Python Environment Setup

Make sure Python 3 is installed:

```bash
python3 --version
```

Install MLX if needed:

```bash
pip install mlx
```

Verify MLX installation:

```bash
python3 -c "import mlx"
```

The app checks for Python and MLX automatically before launching distributed jobs.

---

## How It Works

1. Launch the app on multiple Macs
2. Each device advertises itself and listens for peer discovery
3. The app discovers nearby devices and displays them in the interface
4. The system builds a topology graph based on detected connections
5. One node acts as the cluster leader and coordinates cluster state
6. The app validates Python and MLX availability on participating devices
7. A Python script can then be launched across the cluster using MLX

---

## Typical Workflow

1. Open the app on all participating Macs
2. Wait for devices to appear in the discovery view
3. Confirm that the topology graph reflects the current connections
4. Resolve any Python or MLX environment warnings
5. Select and upload a Python script
6. Launch the distributed workload
7. Monitor execution through the terminal window and app UI

---

## Project Architecture

### Core Components

* Discovery Service — Handles peer advertisement, browsing, and cluster updates.
* Cluster Leader / Coordination Logic — Manages leader responsibilities, peer communication, and shared cluster state.
* Topology / Connection Monitoring — Detects link changes and keeps topology information current.
* Graph Visualization — Converts device and connection data into a visual topology graph.
* Runtime / Python Environment Manager — Verifies Python and MLX availability and prepares launch execution.
* Launch Workflow — Provides the interface for selecting and launching distributed Python jobs.

---

## Troubleshooting

### Devices are not appearing

* Make sure the app is open on all Macs
* Confirm that all devices are on the same network
* Check that local network permissions are enabled
* Restart the app if discovery stalls

### Topology graph is incorrect

* Check cable connections
* Reconnect the cable and wait for refresh
* Verify that the devices support the required connection mode

### Python not found

* Install Python 3
* Make sure it is accessible from the shell environment

### MLX not found
Install MLX with pip install mlx
Then verify with python3 -c "import mlx"

### Launch does not start correctly

* Confirm all nodes are still connected
* Check Python and MLX status on each device
* Review terminal output for errors
* Rebuild and relaunch the app if needed

---

## Limitations

* Best suited for small clusters of Macs
* Relies on compatible macOS and Python environments across devices
* Topology detection depends on available hardware connections
* Focuses on guided setup and launch rather than large-scale orchestration

---

## Future Work

* Currently, Setup Assistant only supports ring backend
* Future versions of the app will support other backends such as JACCL, NCCL, and MPI
* Enabling RDMA for low latency communication, which is needed for JACCL

---

## License

This project is licensed under the MIT License. See the LICENSE file for details.