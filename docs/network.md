# Network

How the cluster's networks fit together. Change this file in the same PR as any CIDR change.

## Address plan

All ranges are private (RFC 1918) and none overlap.

| Network | CIDR | Defined in | Status |
|---|---|---|---|
| Oracle VCN | `10.10.0.0/16` | `terraform/envs/lab/main.tf` (`vcn_cidr`) | in use |
| ↳ workers subnet | `10.10.1.0/24` | computed in `modules/oci-worker` (`cidrsubnet(vcn, 8, 1)`) | in use |
| AWS VPC | `10.20.0.0/16` | — | planned, step 1.8 |
| GCP VPC | `10.30.0.0/16` | — | planned, step 4.2 |
| WireGuard mesh (`wg0`) | `10.200.0.0/24` | — | planned, step 3.1 |
| Kubernetes pods (Calico) | `10.244.0.0/16` | — | planned, kubeadm `podSubnet` |
| Kubernetes services | `10.96.0.0/12` | — | planned, kubeadm default `serviceSubnet` |

## Rules

- **No overlaps, ever.** The clouds are joined by a WireGuard mesh, and a node routes by destination address. If two networks share a range, a packet to an address in it has no single correct route. The same goes for pod and service ranges: they are routed across `wg0` too.
- **Second octet = cloud** (`10` Oracle, `20` AWS, `30` GCP). An address in a log tells you where the host is.
- **One `/16` per cloud, `/24` per subnet.** Room for 256 subnets per cloud; nothing here will come close.
- **Keep clear of common home LANs** (`192.168.0.0/16`) and Docker's defaults (`172.17.0.0/16` and the `172.18–31` pool): the operator's laptop joins the mesh and must route to the cluster without conflicts.
- **The cloud assigns host addresses.** Terraform sets ranges, not host IPs; node IPs come from module outputs (`terraform output`), not from this file.

## Oracle (lab)

- One VCN, one **regional** subnet (spans all availability domains; Madrid has one).
- Default route `0.0.0.0/0 → internet gateway`; traffic inside the VCN is routed locally.
- OCI reserves the first two and the last address of every subnet: `10.10.1.0`, `.1` (gateway), `.255`.
- Internal DNS: `<host>.workers.lab.oraclevcn.com`, resolvable only inside the VCN.

Security list (stateful; applied to every VNIC, so it also filters traffic between workers in the same subnet):

| Direction | Protocol | Port | Peer | Why |
|---|---|---|---|---|
| in | TCP | 22 | `ssh_allowed_cidrs` | SSH for the first Ansible run. Set to `[]` once the mesh is up (step 3.1) |
| in | UDP | `public_udp_ports` (51820) | `0.0.0.0/0` | WireGuard from peers in other clouds |
| in | all | all | `10.10.0.0/16` | traffic between nodes in the VCN |
| in | ICMP 3/4 | — | `0.0.0.0/0` | "fragmentation needed" for Path MTU Discovery |
| out | all | all | `0.0.0.0/0` | updates, image pulls, WireGuard handshakes, API server |

## MTU

Each encapsulation layer adds headers, so the inner MTU shrinks:

| Layer | MTU | Overhead |
|---|---|---|
| internet path between clouds | 1500 | — (OCI NICs use 9000 inside the VCN, but WireGuard crosses the internet) |
| `wg0` (WireGuard over IPv4) | 1420 | 80 bytes |
| Calico VXLAN over `wg0` | 1370 | 50 bytes |

A wrong MTU shows up as connections that open but hang on large transfers (`scp`, `kubectl logs`, image pulls). Blocking ICMP "fragmentation needed" causes the same symptom — hence the ICMP rule above. To be verified in step 5.1.
