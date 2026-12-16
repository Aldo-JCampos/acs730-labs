# Final Project Report

## Demo video
<PASTE LINK HERE - anyone with the link can view>

## 1. Architecture overview
TODO

## 2. VM vs container: the split and why
The backend runs on an EC2 VM built from a Packer golden AMI configured by Ansible, because it is the long-lived service that benefits from a fixed, pre-baked image, a stable address and OS-level configuration that a pod would not give me. The frontend runs as a pod on Kubernetes because it is stateless, was already containerised in Week 4, and can be rebuilt and rolled out (or rolled back) on every merge to `main` by the self-hosted-runner pipeline.

## 3. Credentials
TODO

## 4. One design decision defended
TODO

## 5. Measurements
TODO

## 6. What I would do differently if I started over
TODO

## 7. Course retrospective
TODO
<!-- cold start 2026-12-16T20:38:07Z -->
