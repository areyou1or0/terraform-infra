
Small Terraform project to learn provisioning a full EKS stack (VPC, cluster, node group) with basic security hardening — private API, IRSA, KMS for secrets, control-plane logging.

### Prerequisites

```
brew install awscli eksctl kubectl helm jq
aws configure
```

Configure your AWS credentials:

```
aws configure --profile eks-admin
```

This creates a new profile named eks-admin so it doesn’t overwrite your default AWS CLI credentials. Verify your credentials:

```
aws sts get-caller-identity
```

Note: Make sure the eks-admin user has the required IAM permissions for EKS and CloudFormation (e.g., eks:*, ec2:*, iam:*, cloudformation:*).

### 3 different approach to build your cluster
1. Quickly deploy a basic cluster (default settings — to test out pods, networking, Kyverno)
2. Deploy a hardened cluster (with IRSA, OIDC, restricted node roles)
3. Write all this as code in a GitHub repo from the beginning


# 1. Deploy a basic cluster (no security hardening)

This command uses eksctl to create a basic EKS [cluster](https://eksctl.io/usage/creating-and-managing-clusters/) in AWS with the following settings: 

- --name busra-eks-demo: sets the cluster name.
- --version 1.33: specifies the Kubernetes version to use. You can find the list of supported EKS versions here: https://docs.aws.amazon.com/eks/latest/userguide/kubernetes-versions.html As of now, 1.33 is the latest stable version supported by EKS.
- --region eu-central-1: deploys the cluster in the Frankfurt AWS region.
- --nodegroup-name default-ng: names the initial managed node group.
- --node-type t3.medium: sets EC2 instance type for the nodes.
- --nodes 2: starts with 2 worker nodes.
- --nodes-min 1, --nodes-max 3: enables autoscaling between 1 and 3 nodes.
- --managed: uses AWS-managed node groups (easier updates, built-in IAM).
- --profile eks-admin: uses the AWS profile you configured earlier with admin credentials.


```
eksctl create cluster \
  --name busra-eks-demo \
  --version 1.33 \
  --region eu-central-1 \
  --nodegroup-name default-ng \
  --node-type t3.medium \
  --nodes 2 \
  --nodes-min 1 \
  --nodes-max 3 \
  --managed \
  --profile eks-admin
```

This will take ~10–15 minutes. Behind the Scenes, when you run this, eksctl:

- Creates CloudFormation stacks to provision the entire cluster:
	- One stack for the EKS control plane (API server, etcd, IAM roles)
	- One stack for the managed node group (EC2 worker nodes)
- Provisions a VPC and networking:
	- Public and private subnets across 3 Availability Zones
	- Route tables, Internet Gateway, NAT Gateway (for egress from private subnets)
- Creates IAM roles and instance profiles:
	- For the EKS control plane to manage the cluster
	- For the EC2 nodes to authenticate to the API server and pull containers
- Installs essential Kubernetes addons:
	- CoreDNS
	- kube-proxy
	- VPC CNI plugin (for networking)
	- metrics-server (optional, but included by default)


Once done, test the cluster:

```
aws eks --region eu-central-1 update-kubeconfig --name busra-eks-demo --profile eks-admin
```

This command:
- Fetches cluster access details (like the API server endpoint and certificate)
- Generates or updates your local kubeconfig file (usually at ~/.kube/config) so that kubectl knows how to connect to your EKS cluster
- Sets up authentication using your AWS IAM profile (eks-admin in this case) so you can run commands like: ```kubectl get nodes```

Let's run some commands to verify our understanding of fundamentals and components:

### etcd

Managed by EKS — not directly visible. But you can test that etcd is storing your cluster state by querying things like secrets, configs, and pods (which are persisted in etcd):

```
kubectl get secrets -A
kubectl get configmaps -A
kubectl get pods -A
```

Note that ```-A``` shows all namespaces, useful for seeing system pods and not just user workloads.

### API Server

Test that you’re talking to the API server:

```
kubectl version --short
kubectl api-resources
```

To check what you (or your IAM identity) are allowed to do:

```
kubectl auth can-i list pods --all-namespaces
kubectl auth can-i create deployments -n default
```

### Controller Manager + Scheduler, Pods and Workloads

You can't query these directly, but you can see them in action.

Controller manager: Try creating a pod and deleting it. Controller will recreate it:
```
kubectl run testpod --image=nginx
kubectl get pods
kubectl describe pod demo-pod
kubectl delete pod testpod
```

This creates a standalone Pod, not part of any higher-level controller like a Deployment or ReplicaSet. It's a one-off object.
You’ll notice it'll be deleted because no other controller is watching that pod & it's not controlled by a ReplicaSet. Try the same with a deployment (which is managed):

```
kubectl create deployment nginx-deploy --image=nginx
kubectl delete pod -l app=nginx-deploy
kubectl get pods  
kubectl get deployments
kubectl get rs
```
New pod will appear again, thanks to controller. Remember: Deployments are built on ReplicaSets.

Scheduler: You can watch where pods are scheduled:

```
kubectl get pods -o wide
```

You’ll see the NODE column — this shows the decision made by the scheduler. (something like: ip-192-168-29-40.eu-central-1.compute.internal - That’s the EC2 node in your EKS cluster that the Scheduler chose for this pod.)

### Worker Nodes

See your nodes:

```
kubectl get nodes -o wide
```

Check if kubelet is working by seeing node health:

```
kubectl describe node <node-name>
```

Check logs from system pods (kube-proxy, etc.):

This shows all system-level pods that Kubernetes uses to manage and operate the cluster.

```
kubectl get pods -n kube-system
```

This fetches logs for all kube-proxy pods. These logs show:

- Syncing iptables rules: kube-proxy is updating the iptables rules on your node to reflect the current Service and Pod mappings.
- Reloading service iptables data: It's recalculating which ports and IPs map to which pods.
- SyncProxyRules complete: It finished syncing and applying routing rules.

```
kubectl logs -n kube-system -l k8s-app=kube-proxy
```


### Security Risks by Default

Unless NetworkPolicies are explicitly defined, pods can talk to each other freely — all egress and ingress is open. Confirm you have no policies

```
kubectl get networkpolicy
```

That means there’s no firewall in place at the pod level. Deploy 2 pods and ping each other

```
kubectl run pod-a --image=busybox -- sleep 3600
kubectl run pod-b --image=busybox -- sleep 3600
```

Check the IP address for both pod:

```
kubectl get pods -o wide
```

Let's assume pod-b's IP address is 192.168.17.161. Now exec into pod-a and ping pod-b:

```
kubectl exec -it pod-a -- sh
ping 192.168.17.161
```

This should work — showing the default-allow behavior. Attackers with access to one pod can pivot laterally to others.

Also, by default, pods can consume as much CPU/memory as they want unless limits are enforced.

```
kubectl run no-limits --image=busybox -- sleep 3600
kubectl get pod no-limits -o yaml | grep -A 10 resources:
```

You’ll likely see: resources: {}

One pod can starve others, or crash the node (DoS).

Unless restricted, pods run as root by default.

```
kubectl run root-pod --image=busybox -- sh -c 'id; sleep 3600'
kubectl logs root-pod
```

You’ll see: ``` uid=0(root) gid=0(root) groups=...```

If the container is vulnerable and running as root, a container escape could mean host compromise.

HostPath volumes allowed by default. You can try:

```
cat <<EOF | kubectl apply -f -
apiVersion: v1
kind: Pod
metadata:
  name: hostpath-pod
spec:
  containers:
  - name: test
    image: busybox
    command: ["sleep", "3600"]
    volumeMounts:
    - mountPath: /host
      name: host-vol
  volumes:
  - name: host-vol
    hostPath:
      path: /
EOF
```

This will mount the entire host filesystem into the pod at /host. That’s allowed by default. Full host access from inside the container.

Then run:
```
kubectl exec -it hostpath-pod -- sh
ls /host
```

If you see typical Linux root directories (etc, var, home, proc, etc.), you've successfully mounted the host root filesystem. 


### Networking

By default, pods can talk to each other within the cluster (no firewall), but they are **not exposed outside**.

Expose a pod with ClusterIP:

```
kubectl create deployment demo-deploy --image=nginx
kubectl expose deployment demo-deploy --port=80 --target-port=80
kubectl get svc
```

That created a Kubernetes Service named demo-deploy, which acts as a stable internal endpoint for the pods managed by the demo-deploy deployment.

- The ClusterIP gets assigned: 10.100.137.140
- Kubernetes creates a virtual IP and DNS name for the service
- Traffic sent to http://demo-deploy (or http://10.100.137.140) will load balance across the pods in the deployment
- But all of this is only reachable inside the cluster.

Now let's expose via NodePort:

```
kubectl create deployment demo-deploy2 --image=nginx
kubectl expose deployment demo-deploy2 --type=NodePort --port=80
```

See assigned port:

```
kubectl get svc
NAME           TYPE        CLUSTER-IP       EXTERNAL-IP   PORT(S)        AGE
demo-deploy    ClusterIP   10.100.137.140   <none>        80/TCP         3m49s
demo-deploy2   NodePort    10.100.164.77    <none>        80:30747/TCP   6s
kubernetes     ClusterIP   10.100.0.1       <none>        443/TCP        44m
busra@Mac ~ % 
```

Here you see EXTERNAL-IP <none> because this column in ```kubectl get svc``` only applies to LoadBalancer services, not NodePort.

As a summary; the first kubectl expose command creates a ClusterIP service, exposing the deployment internally within the cluster, while the second kubectl expose with --type=NodePort exposes the same deployment to the outside world via a high port on each worker node’s public IP.

Note: When using NodePort services on EKS, you must manually allow the corresponding port (e.g., 30000–32767) in the EC2 security group attached to your worker nodes — AWS blocks these ports by default for security reasons. Afterwards, when running curl with the EC2 server address, you should see the nginx default page content. 

```
kubectl get nodes -o wide

NAME                                              STATUS   ROLES    AGE   VERSION                INTERNAL-IP      EXTERNAL-IP     OS-IMAGE         KERNEL-VERSION                  CONTAINER-RUNTIME
ip-192-168-29-40.eu-central-1.compute.internal    Ready    <none>   40m   v1.29.15-eks-3abbec1   192.168.29.40    3.75.234.114    Amazon Linux 2   5.10.240-238.959.amzn2.x86_64   containerd://1.7.27
ip-192-168-46-162.eu-central-1.compute.internal   Ready    <none>   40m   v1.29.15-eks-3abbec1   192.168.46.162   18.194.49.255   Amazon Linux 2   5.10.240-238.959.amzn2.x86_64   containerd://1.7.27
curl http://3.75.234.114:30747
```


### RBAC

Check what you're allowed to do:

```
kubectl auth can-i create pods
kubectl auth can-i get secrets -n kube-system
```

See cluster roles:

```
kubectl get clusterroles
kubectl get clusterrolebindings
```


### Cleanup

To delete your test cluster and avoid AWS charges:

```
eksctl delete cluster --name busra-eks-demo --region eu-central-1 --profile eks-admin
```

# 2. Deploy a hardened cluster

This will be different than the previous option. Now we'll build up a yaml file with all the settings we'd like to implement and simply run this command to build the cluster with hardening in place:

```
eksctl create cluster -f hardened-cluster.yaml --profile eks-admin
```

Let's work on the ```hardened-cluster.yaml``` file content first with explanations:

We're using a cluster configuration template based on the official eksctl documentation: https://eksctl.io/usage/creating-and-managing-clusters/

We'll harden the following sections step by step, with each section explained and configured explicitly in YAML:

- iam: Enable IAM OIDC provider to allow fine-grained identity access via IRSA (IAM Roles for Service Accounts).
- cloudWatch: Enable control plane logging to CloudWatch for audit, auth, and API call visibility.
- vpc: Use custom VPC configuration (instead of default) for subnet separation, NAT Gateway control, and tighter routing.
- availabilityZones: Specify multiple AZs for high availability and fault tolerance.
- nodeGroups: Add hardened managed node groups with restricted IAM policies, no SSH access, and limited instance permissions.
- (optional): We'll later add addons like VPC CNI and CoreDNS with stricter config, and admission controllers like Kyverno.

## Step 1: IAM, Cloudwatch and VPC

We begin our hardened EKS cluster by defining IAM, logging, and networking settings. The first two lines are standard for all eksctl templates:

```yaml
apiVersion: eksctl.io/v1alpha5
kind: ClusterConfig
```

Then, under metadata, we define basic cluster properties like name, region, and Kubernetes version.

This section configures three key areas:

- IAM (withOIDC): Enables IAM Roles for Service Accounts (IRSA), allowing pods to assume fine-grained IAM roles via Kubernetes service accounts.(https://eksctl.io/usage/iam-permissions-boundary/)
- CloudWatch Logging: Enables control plane logs for visibility into Kubernetes API, authentication events, scheduling decisions, and controller activity. (https://eksctl.io/usage/cloudwatch-cluster-logging/)
- VPC Configuration: We define public and private subnets, and enable a single NAT gateway for egress from private subnets. This enables better control over pod networking and limits unnecessary exposure. (https://eksctl.io/usage/vpc-configuration/)

```yaml
apiVersion: eksctl.io/v1alpha5
kind: ClusterConfig

metadata:
  name: hardened-eks
  region: eu-central-1
  version: "1.33"

iam:
  withOIDC: true   

cloudWatch:
  clusterLogging:
    enableTypes: ["api", "audit", "authenticator", "controllerManager", "scheduler"]

vpc:
  nat:
    gateway: Single   
```

The reason these subnet blocks are empty ({}) is we tell eksctl to auto-generate the subnets. We say: create public and private subnets in these Availability Zones, but I don’t want to define the CIDR ranges or settings myself — just use sensible defaults.

## Step 2: Hardened Node Groups

After configuring the control plane and networking, we define the node groups — the actual EC2 instances that run your workloads. (https://eksctl.io/usage/nodegroups/)

In this step, we apply the following hardening measures:

- amiFamily: AmazonLinux2023 (Ensures compatibility with EKS and uses a hardened, AWS-managed base image.)
- ssh.allow: false (Disables SSH access to nodes. Reduces attack surface — no admin login.)
- iam.attachPolicyARNs (Grants only minimal required permissions to worker nodes.)
- instanceTypes (Choose instance types suitable for production (e.g., t3.medium, m5.large).)
- desiredCapacity, min, max (Enables autoscaling.)
- privateNetworking: true (Ensures nodes are only in private subnets, unreachable from internet.)
- volumeEncrypted: true (This will encrypt all EC2 instance volumes (EBS) by default. - uses AWS-managed default key, if you'd like to use customer-managed KMS key, you can specify it with volumeKmsKeyID with a KMS key ARN)

```yaml
managedNodeGroups:
  - name: hardened-ng
    amiFamily: AmazonLinux2023
    instanceType: t3.medium
    desiredCapacity: 2
    minSize: 1
    maxSize: 3
    privateNetworking: true
    volumeEncrypted: true
    ssh:
	  allow: false
	iam:
	  withAddonPolicies:
	  imageBuilder: true
	  autoScaler: true
	  cloudWatch: true
	  ebs: true
	  efs: true
```

This configuration ensures:
- Your nodes are never publicly accessible
- Only necessary IAM permissions are granted
- No one can SSH into the nodes (which you normally don’t need in Kubernetes)


## Step 3: Kubernetes Add-ons

EKS automatically installs some default add-ons (like CoreDNS and kube-proxy), but in a hardened setup, we want more visibility, control, and policy enforcement. (https://eksctl.io/usage/addons/)

Add-ons we'll configure:

- CoreDNS (DNS for service discovery inside the cluster)
- kube-proxy (Maintains network rules on nodes)
- VPC CNI plugin (Handles pod networking in VPC (enables secondary IPs per pod))
- metrics-server (Collects CPU/memory metrics (required by kubectl top, autoscaling))
- Kyverno (Policy engine to enforce security controls on resources)

```yaml
addons:
  - name: vpc-cni
    version: latest
    attachPolicyARNs:
      - arn:aws:iam::aws:policy/AmazonEKS_CNI_Policy

  - name: kube-proxy
    version: latest

  - name: coredns
    version: latest

  - name: metrics-server
    version: latest

```

Note: Kyverno is not an official AWS-managed add-on, so we’ll install it manually using Helm after cluster creation. We'll also use it to enforce:

- no hostPath mounts
- disallow runAsRoot
- require resource limits/requests
- block privileged pods



## Step 4: Locking down API server access (accessConfig) & Enabling Network Policy Support (networkPolicy)

By default, the API server is publicly accessible. Let’s restrict this.

```yaml
kubernetesNetworkConfig:
  accessConfig:
    publicAccess: false
    privateAccess: true
```
This restricts access to API server from within the VPC only (recommended for production). 


## Step 5: Secrets Manager

Run this command to create a KMS key:

```
aws kms create-key \
  --description "EKS secrets encryption key" \
  --region eu-central-1 \
  --profile eks-admin
```

This will give you the ARN for the KMS key, now add this in your yaml configuration

```yaml
secretsEncryption:
  keyARN: arn:aws:kms:eu-central-1:YOUR_ACCOUNT_ID:key/YOUR_KEY_ID
```

## Step 6: Deploy the cluster

```yaml
apiVersion: eksctl.io/v1alpha5
kind: ClusterConfig

metadata:
  name: hardened-eks-v2
  region: eu-central-1
  version: "1.33"

iam:
  withOIDC: true

cloudWatch:
  clusterLogging:
    enableTypes:
      - api
      - audit
      - authenticator
      - controllerManager
      - scheduler

vpc:
  nat:
    gateway: Single
  clusterEndpoints:
    publicAccess: false
    privateAccess: true

managedNodeGroups:
  - name: hardened-ng
    amiFamily: AmazonLinux2023
    instanceType: t3.medium
    desiredCapacity: 2
    minSize: 1
    maxSize: 3
    privateNetworking: true
    ssh:
      allow: false
    volumeEncrypted: true
    volumeKmsKeyID: arn:aws:kms:eu-central-1:YOUR_ACCOUNT_ID:key/YOUR_KEY_ID
    iam:
      withAddonPolicies:
        imageBuilder: true
        autoScaler: true
        cloudWatch: true
        ebs: true
        efs: true

addons:
  - name: vpc-cni
    version: latest
    attachPolicyARNs:
      - arn:aws:iam::aws:policy/AmazonEKS_CNI_Policy

  - name: kube-proxy
    version: latest

  - name: coredns
    version: latest

  - name: metrics-server
    version: latest

secretsEncryption:
  keyARN: arn:aws:kms:eu-central-1:YOUR_ACCOUNT_ID:key/YOUR_KEY_ID
```

Now run this command to create the cluster:

```
eksctl create cluster -f hardened-cluster.yaml --profile eks-admin
```



### Post cluster deployment:


After the cluster is created, we'll configure further settings such as:

- Install Kyverno or Gatekeeper
- Create IRSA roles for apps as needed
- Apply Kyverno policies (e.g., require-limits)
- Add HPA and resource quotas
- Network Policies
- Add Pod Security Standard (restricted baseline)


If you don’t define CPU/memory requests and limits:

- Pods can starve others or overload the node
- A broken pod can eat all memory and crash the node (DoS)
- Cluster autoscaler doesn’t know how to scale appropriately

For every Deployment or Pod you define later, include:

```yaml

resources:
  requests:
    cpu: "100m"
    memory: "128Mi"
  limits:
    cpu: "500m"
    memory: "256Mi"
```



### Cleanup

To delete your test cluster and avoid AWS charges:

```
eksctl delete cluster --name hardened-eks --region eu-central-1 --profile eks-admin
```


# Deploy the EKS Cluster with Terraform

We’ll now create and manage your hardened EKS cluster using Terraform, following infrastructure-as-code best practices. This approach gives you full version control, reproducibility, and automation via GitHub Actions.

The plan is:
- Create a new Terraform project locally
- Organize the code into reusable modules (VPC, EKS, EC2)
- Push the code to GitHub
- Set up GitHub Actions for CI/CD
- Store AWS credentials securely as GitHub repo secrets
- Deploy infrastructure with a pull request or push

We’ll use a clean structure like this:

```
k8-terraform-demo/
│
├── modules/
│   ├── eks/                   # EKS cluster module
│   ├── vpc/                   # VPC and subnets module
│   └── eks_nodegroup/         # node groups
│
├── environments/
│   └── dev/         # Dev environment calling the modules
│
└── .github/
    └── workflows/   # GitHub Actions for automation
```

### Step 1: Create the Project Locally

Run these commands on your laptop to get started:

```
mkdir -p k8-terraform-demo/modules/eks
mkdir -p k8-terraform-demo/modules/vpc
mkdir -p k8-terraform-demo/modules/eks_nodegroup
mkdir -p k8-terraform-demo/environments/dev
mkdir -p k8-terraform-demo/.github/workflows
cd k8-terraform-demo
```

Each module contains its own main.tf, variables.tf, and outputs.tf.

### Step 2: Add AWS Credentials as GitHub Secrets

Go to your GitHub repo → Settings → Secrets and variables → Actions → New repository secret, and add:

AWS_ACCESS_KEY_ID
AWS_SECRET_ACCESS_KEY

These will be used by GitHub Actions to authenticate and run terraform plan and apply.

### Step 3: Push the Code to GitHub

```
git init
git remote add origin https://github.com/areyou1or0/busra-infra.git
git add .
git commit -m "Initial commit: hardened EKS setup"
git push -u origin main
```

### Step 4: Trigger Terraform Workflow

A GitHub Actions workflow is already set up under .github/workflows/terraform.yml. It handles:

- terraform init
- terraform plan
- terraform apply (on manual trigger only)

This setup is intentionally minimal to help you build and harden EKS gradually.

- **Backend:** Set the S3 bucket name in `environments/dev/backend.tf` (bucket + DynamoDB table must exist).
- **Secrets:** `cp terraform.tfvars.example terraform.tfvars` in `environments/dev` and fill in the KMS key ARN.
- EKS audit logs are on by default (`enabled_log_types`).

### Publishing as a new public repo

1. On GitHub: **New repository** → pick a name, leave it empty (no README).
2. Copy this project into a new folder and remove `.git` (so you don’t carry over history):
   ```bash
   cp -r /path/to/busra-infra /path/to/your-new-repo-name
   rm -rf /path/to/your-new-repo-name/.git
   ```
3. Init and push:
   ```bash
   cd /path/to/your-new-repo-name
   git init
   git add .
   git commit -m "Terraform for a small scalable EKS infra"
   git remote add origin https://github.com/YOUR_USERNAME/your-new-repo-name.git
   git branch -M main
   git push -u origin main
   ```
   The new repo has no prior history.
