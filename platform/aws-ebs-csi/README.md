# AWS EBS gp3 storage

Reusable for Ubuntu and Talos clusters on EC2. The CSI (Container Storage Interface) driver creates and attaches EBS volumes for PersistentVolumeClaims (PVCs).

```mermaid
flowchart LR
  A[PVC requests gp3] --> B[EBS CSI controller]
  B -->|IRSA temporary credentials| C[AWS EC2 API]
  C --> D[Encrypted gp3 volume in worker AZ]
  D --> E[EBS CSI node mounts volume]
```

## Setup order

1. Configure the [shared AWS workload identity](../aws-workload-identity/) for the controller service account `kube-system/ebs-csi-controller-sa`. Review the EBS permissions, including the [AWS tag-scoped policy](https://docs.aws.amazon.com/aws-managed-policy/latest/reference/AmazonEBSCSIDriverPolicyV2.html). Do not grant broad EBS permissions to node roles.
2. Install a compatible, pinned [AWS EBS CSI Helm chart](https://github.com/kubernetes-sigs/aws-ebs-csi-driver/blob/master/docs/install.md). Configure the controller's AWS region and IRSA service account. Enable node host networking for IMDSv2 metadata with hop limit 1; do not increase the instance hop limit for all pods. Review the selected OS's CSI mount requirements.
3. After the CSI controller and node DaemonSet are healthy, apply the common StorageClass:

   ```bash
   kubectl apply -f platform/aws-ebs-csi/gp3.yaml
   kubectl get storageclass gp3
   ```

4. Test with a PVC that requests `storageClassName: gp3` and a Pod mounting that claim. Verify binding, writing, remounting and deletion.

`WaitForFirstConsumer` creates the volume in the selected worker's Availability Zone. EBS is not shared multi-node filesystem storage and does not provide cross-AZ data replication. The class is not marked as default until the storage test passes. Reclaim policy Delete suits disposable labs; retain or back up important data before teardown. Delete test claims and verify EBS volumes are removed before destroying the cluster; Terraform does not track CSI-created volumes.

The StorageClass is provided; driver, IRSA and end-to-end AWS validation are still pending.
