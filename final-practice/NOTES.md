# Final Practice -- Notes

## Task 5: the monitoring signal

Had it existed beforehand, the AvailableReplicas alarm would have shown that the broken Deployment had no available Pods, because its labels did not match the selector and its container port was 8080 while the app listens on 8000. I chose fewer than 2 for three 60-second periods because a healthy rollout with 2 replicas and maxUnavailable 0 should never drop below 2, while three minutes ignores a brief Pod restart.
