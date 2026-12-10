Important prerequisites (Works only on 24.04 , change script if otherwise required)
- Ubuntu 24.04 on x86_64.
- NVIDIA GPU driver already installed and working (nvidia-smi).
- Approximately 150 GB disk space recommended.
- CloudPe firewall ports configured separately.

What the script automates
1. Checks Ubuntu 24.04, architecture and NVIDIA driver.
2. Installs Docker Engine and Docker Compose.
3. Installs NVIDIA Container Toolkit.
4. Configures Docker GPU access and tests it.
5. Clones the Isaac Sim repository.
6. Detects your VM's public IP.
7. Pulls NVIDIA Isaac Sim 6.2.0 from NGC.
8. Waits for Isaac Sim to become healthy.
9. Builds and launches the Web Viewer.
10. Displays your browser URL.

How to run it on a new VM
First, transfer the downloaded script to your VM. From your PC, you can use:
scp setup-isaac-sim-6.2.0.sh root@YOUR_VM_IP:/root/


Then SSH into the VM and run:
chmod +x setup-isaac-sim-6.2.0.sh

./setup-isaac-sim-6.2.0.sh

If script does not start WebViewer (Sometimes docker returns unhealthy container for a minute)
//run from root 
ISAACSIM_HOST=<YOUR_VM_PUBLIC_IP> \
ISAAC_SIM_IMAGE=nvcr.io/nvidia/isaac-sim:6.2.0 \
docker compose -p isim -f tools/docker/docker-compose.yml up --build -d web-viewer

Web Viewer:   http://<YOUR_VM_PUBLIC_IP>:8210