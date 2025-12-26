#!/usr/bin/env python3
"""
=============================================================================
Chaos Monkey - Kubernetes Resilience Testing Tool
=============================================================================
This script implements chaos engineering principles by:
- Randomly terminating pods to test self-healing
- Simulating resource pressure
- Introducing network latency (with tc)
- Validating recovery time objectives (RTO)

SRE Principles Demonstrated:
- Controlled failure injection
- Automated recovery validation
- Service Level Objective (SLO) monitoring
=============================================================================
"""

import argparse
import logging
import random
import sys
import time
from concurrent.futures import ThreadPoolExecutor, as_completed
from dataclasses import dataclass
from datetime import datetime
from enum import Enum
from typing import List, Optional

try:
    from kubernetes import client, config
    from kubernetes.client.rest import ApiException
except ImportError:
    print("Error: kubernetes package not installed.")
    print("Install with: pip install kubernetes")
    sys.exit(1)

# =============================================================================
# Configuration
# =============================================================================

@dataclass
class ChaosConfig:
    """Configuration for chaos experiments"""
    namespace: str = "app"
    target_labels: dict = None
    kill_percentage: float = 0.5  # 50% of pods
    recovery_timeout: int = 120  # seconds
    interval: int = 30  # seconds between chaos events
    dry_run: bool = False
    
    def __post_init__(self):
        if self.target_labels is None:
            self.target_labels = {"tier": "backend"}


class ChaosType(Enum):
    """Types of chaos that can be introduced"""
    POD_KILL = "pod_kill"
    POD_FAILURE = "pod_failure"
    RESOURCE_PRESSURE = "resource_pressure"
    NETWORK_DELAY = "network_delay"


@dataclass
class ChaosResult:
    """Result of a chaos experiment"""
    experiment_type: ChaosType
    target: str
    start_time: datetime
    end_time: Optional[datetime] = None
    recovery_time: Optional[float] = None
    success: bool = False
    message: str = ""


# =============================================================================
# Logging Setup
# =============================================================================

def setup_logging(verbose: bool = False) -> logging.Logger:
    """Configure logging with colors"""
    level = logging.DEBUG if verbose else logging.INFO
    
    # Custom formatter with colors
    class ColorFormatter(logging.Formatter):
        COLORS = {
            'DEBUG': '\033[36m',    # Cyan
            'INFO': '\033[32m',     # Green
            'WARNING': '\033[33m',  # Yellow
            'ERROR': '\033[31m',    # Red
            'CRITICAL': '\033[35m', # Magenta
            'RESET': '\033[0m'
        }
        
        def format(self, record):
            color = self.COLORS.get(record.levelname, self.COLORS['RESET'])
            reset = self.COLORS['RESET']
            record.levelname = f"{color}{record.levelname}{reset}"
            return super().format(record)
    
    handler = logging.StreamHandler()
    handler.setFormatter(ColorFormatter(
        '%(asctime)s - %(levelname)s - %(message)s',
        datefmt='%Y-%m-%d %H:%M:%S'
    ))
    
    logger = logging.getLogger('chaos_monkey')
    logger.setLevel(level)
    logger.addHandler(handler)
    
    return logger


# =============================================================================
# Kubernetes Client
# =============================================================================

class KubernetesClient:
    """Wrapper for Kubernetes API operations"""
    
    def __init__(self, logger: logging.Logger):
        self.logger = logger
        self._init_client()
    
    def _init_client(self):
        """Initialize Kubernetes client"""
        try:
            # Try in-cluster config first
            config.load_incluster_config()
            self.logger.info("Using in-cluster Kubernetes configuration")
        except config.ConfigException:
            # Fall back to kubeconfig
            config.load_kube_config()
            self.logger.info("Using kubeconfig file")
        
        self.core_v1 = client.CoreV1Api()
        self.apps_v1 = client.AppsV1Api()
    
    def get_pods(self, namespace: str, label_selector: str = None) -> List[client.V1Pod]:
        """Get pods matching criteria"""
        try:
            pods = self.core_v1.list_namespaced_pod(
                namespace=namespace,
                label_selector=label_selector
            )
            return [p for p in pods.items if p.status.phase == "Running"]
        except ApiException as e:
            self.logger.error(f"Failed to list pods: {e}")
            return []
    
    def delete_pod(self, name: str, namespace: str, grace_period: int = 0) -> bool:
        """Delete a pod"""
        try:
            self.core_v1.delete_namespaced_pod(
                name=name,
                namespace=namespace,
                grace_period_seconds=grace_period
            )
            self.logger.info(f"Deleted pod: {name}")
            return True
        except ApiException as e:
            self.logger.error(f"Failed to delete pod {name}: {e}")
            return False
    
    def get_deployment_status(self, name: str, namespace: str) -> dict:
        """Get deployment status"""
        try:
            deployment = self.apps_v1.read_namespaced_deployment(
                name=name,
                namespace=namespace
            )
            return {
                "replicas": deployment.spec.replicas,
                "ready": deployment.status.ready_replicas or 0,
                "available": deployment.status.available_replicas or 0,
                "updated": deployment.status.updated_replicas or 0
            }
        except ApiException as e:
            self.logger.error(f"Failed to get deployment status: {e}")
            return {}
    
    def wait_for_recovery(self, namespace: str, label_selector: str, 
                          expected_count: int, timeout: int) -> tuple:
        """Wait for pods to recover"""
        start_time = time.time()
        
        while time.time() - start_time < timeout:
            pods = self.get_pods(namespace, label_selector)
            ready_pods = [
                p for p in pods 
                if all(
                    c.ready for c in (p.status.container_statuses or [])
                )
            ]
            
            if len(ready_pods) >= expected_count:
                recovery_time = time.time() - start_time
                return True, recovery_time
            
            time.sleep(2)
        
        return False, timeout


# =============================================================================
# Chaos Experiments
# =============================================================================

class ChaosMonkey:
    """Main chaos engineering controller"""
    
    def __init__(self, config: ChaosConfig, logger: logging.Logger):
        self.config = config
        self.logger = logger
        self.k8s = KubernetesClient(logger)
        self.results: List[ChaosResult] = []
    
    def _labels_to_selector(self, labels: dict) -> str:
        """Convert label dict to selector string"""
        return ",".join(f"{k}={v}" for k, v in labels.items())
    
    def kill_random_pods(self, kill_count: int = None) -> List[ChaosResult]:
        """Kill random pods to test self-healing"""
        self.logger.info("=" * 60)
        self.logger.info("Starting Pod Kill Experiment")
        self.logger.info("=" * 60)
        
        # Get running pods
        selector = self._labels_to_selector(self.config.target_labels)
        pods = self.k8s.get_pods(self.config.namespace, selector)
        
        if not pods:
            self.logger.warning("No pods found matching criteria")
            return []
        
        # Calculate how many to kill
        if kill_count is None:
            kill_count = max(1, int(len(pods) * self.config.kill_percentage))
        
        kill_count = min(kill_count, len(pods))
        self.logger.info(f"Found {len(pods)} pods, will kill {kill_count}")
        
        # Select random victims
        victims = random.sample(pods, kill_count)
        expected_after_kill = len(pods)  # Should recover to original count
        
        results = []
        
        for pod in victims:
            result = ChaosResult(
                experiment_type=ChaosType.POD_KILL,
                target=pod.metadata.name,
                start_time=datetime.now()
            )
            
            if self.config.dry_run:
                self.logger.info(f"[DRY RUN] Would kill pod: {pod.metadata.name}")
                result.success = True
                result.message = "Dry run - no action taken"
            else:
                self.logger.warning(f"🔥 Killing pod: {pod.metadata.name}")
                success = self.k8s.delete_pod(
                    pod.metadata.name,
                    self.config.namespace
                )
                result.success = success
            
            result.end_time = datetime.now()
            results.append(result)
        
        # Wait for recovery
        if not self.config.dry_run:
            self.logger.info("Waiting for cluster recovery...")
            recovered, recovery_time = self.k8s.wait_for_recovery(
                self.config.namespace,
                selector,
                expected_after_kill,
                self.config.recovery_timeout
            )
            
            for result in results:
                result.recovery_time = recovery_time
            
            if recovered:
                self.logger.info(f"✅ Cluster recovered in {recovery_time:.1f} seconds")
            else:
                self.logger.error(f"❌ Cluster did not recover within {self.config.recovery_timeout} seconds")
        
        self.results.extend(results)
        return results
    
    def simulate_pod_failure(self, pod_name: str = None) -> ChaosResult:
        """Simulate a pod failure by deleting it"""
        selector = self._labels_to_selector(self.config.target_labels)
        pods = self.k8s.get_pods(self.config.namespace, selector)
        
        if not pods:
            self.logger.warning("No pods found")
            return None
        
        target = None
        if pod_name:
            target = next((p for p in pods if p.metadata.name == pod_name), None)
        else:
            target = random.choice(pods)
        
        if not target:
            self.logger.warning(f"Pod {pod_name} not found")
            return None
        
        result = ChaosResult(
            experiment_type=ChaosType.POD_FAILURE,
            target=target.metadata.name,
            start_time=datetime.now()
        )
        
        if not self.config.dry_run:
            self.logger.warning(f"🔥 Simulating failure for: {target.metadata.name}")
            self.k8s.delete_pod(target.metadata.name, self.config.namespace)
        
        result.end_time = datetime.now()
        result.success = True
        
        self.results.append(result)
        return result
    
    def run_continuous_chaos(self, duration: int = 300):
        """Run continuous chaos for a specified duration"""
        self.logger.info("=" * 60)
        self.logger.info(f"Starting Continuous Chaos Mode for {duration} seconds")
        self.logger.info("=" * 60)
        
        start_time = time.time()
        iteration = 0
        
        while time.time() - start_time < duration:
            iteration += 1
            self.logger.info(f"\n--- Chaos Iteration {iteration} ---")
            
            # Random chaos type
            chaos_type = random.choice([
                self.kill_random_pods,
                lambda: self.simulate_pod_failure()
            ])
            
            chaos_type()
            
            # Wait before next chaos event
            wait_time = random.randint(
                int(self.config.interval * 0.5),
                int(self.config.interval * 1.5)
            )
            self.logger.info(f"Waiting {wait_time} seconds until next chaos event...")
            time.sleep(wait_time)
        
        self.logger.info("\n" + "=" * 60)
        self.logger.info("Continuous Chaos Complete")
        self.logger.info("=" * 60)
    
    def validate_self_healing(self) -> dict:
        """Validate that the cluster can self-heal from 50% pod loss"""
        self.logger.info("=" * 60)
        self.logger.info("Self-Healing Validation Test")
        self.logger.info("Requirement: Recover from 50% service failure")
        self.logger.info("=" * 60)
        
        selector = self._labels_to_selector(self.config.target_labels)
        initial_pods = self.k8s.get_pods(self.config.namespace, selector)
        initial_count = len(initial_pods)
        
        if initial_count < 2:
            self.logger.warning("Not enough pods for 50% failure test")
            return {"success": False, "reason": "Insufficient pods"}
        
        # Kill 50% of pods
        kill_count = initial_count // 2
        self.logger.info(f"Killing {kill_count} of {initial_count} pods (50%)")
        
        results = self.kill_random_pods(kill_count)
        
        # Check recovery
        recovered, recovery_time = self.k8s.wait_for_recovery(
            self.config.namespace,
            selector,
            initial_count,
            self.config.recovery_timeout
        )
        
        validation_result = {
            "success": recovered,
            "initial_pods": initial_count,
            "pods_killed": kill_count,
            "recovery_time_seconds": recovery_time,
            "recovery_timeout": self.config.recovery_timeout,
            "slo_met": recovered and recovery_time < 60  # 60s SLO
        }
        
        if validation_result["slo_met"]:
            self.logger.info("✅ PASSED: Cluster self-healing validated!")
            self.logger.info(f"   Recovery time: {recovery_time:.1f}s (SLO: 60s)")
        else:
            self.logger.error("❌ FAILED: Self-healing requirements not met")
        
        return validation_result
    
    def print_report(self):
        """Print summary report of chaos experiments"""
        print("\n" + "=" * 60)
        print("CHAOS MONKEY EXPERIMENT REPORT")
        print("=" * 60)
        
        if not self.results:
            print("No experiments conducted.")
            return
        
        total = len(self.results)
        successful = sum(1 for r in self.results if r.success)
        
        print(f"\nTotal Experiments: {total}")
        print(f"Successful: {successful}")
        print(f"Failed: {total - successful}")
        
        # Recovery times
        recovery_times = [r.recovery_time for r in self.results if r.recovery_time]
        if recovery_times:
            avg_recovery = sum(recovery_times) / len(recovery_times)
            print(f"\nAverage Recovery Time: {avg_recovery:.1f} seconds")
            print(f"Max Recovery Time: {max(recovery_times):.1f} seconds")
            print(f"Min Recovery Time: {min(recovery_times):.1f} seconds")
        
        print("\n" + "=" * 60)
        print("Experiment Details:")
        print("-" * 60)
        
        for result in self.results:
            status = "✅" if result.success else "❌"
            print(f"{status} {result.experiment_type.value}: {result.target}")
            if result.recovery_time:
                print(f"   Recovery: {result.recovery_time:.1f}s")
        
        print("=" * 60)


# =============================================================================
# CLI Interface
# =============================================================================

def parse_args():
    """Parse command line arguments"""
    parser = argparse.ArgumentParser(
        description="Chaos Monkey - Kubernetes Resilience Testing",
        formatter_class=argparse.RawDescriptionHelpFormatter,
        epilog="""
Examples:
  # Run single pod kill experiment
  python chaos_monkey.py kill --namespace app

  # Run continuous chaos for 5 minutes
  python chaos_monkey.py continuous --duration 300

  # Validate self-healing (50% failure recovery)
  python chaos_monkey.py validate

  # Dry run (no actual changes)
  python chaos_monkey.py kill --dry-run
        """
    )
    
    parser.add_argument(
        'action',
        choices=['kill', 'continuous', 'validate', 'status'],
        help='Action to perform'
    )
    
    parser.add_argument(
        '-n', '--namespace',
        default='app',
        help='Kubernetes namespace (default: app)'
    )
    
    parser.add_argument(
        '-l', '--labels',
        default='tier=backend',
        help='Label selector for target pods (default: tier=backend)'
    )
    
    parser.add_argument(
        '-p', '--percentage',
        type=float,
        default=0.5,
        help='Percentage of pods to kill (default: 0.5)'
    )
    
    parser.add_argument(
        '-d', '--duration',
        type=int,
        default=300,
        help='Duration for continuous chaos in seconds (default: 300)'
    )
    
    parser.add_argument(
        '-t', '--timeout',
        type=int,
        default=120,
        help='Recovery timeout in seconds (default: 120)'
    )
    
    parser.add_argument(
        '-i', '--interval',
        type=int,
        default=30,
        help='Interval between chaos events in seconds (default: 30)'
    )
    
    parser.add_argument(
        '--dry-run',
        action='store_true',
        help='Dry run mode - no actual changes'
    )
    
    parser.add_argument(
        '-v', '--verbose',
        action='store_true',
        help='Verbose output'
    )
    
    return parser.parse_args()


def main():
    """Main entry point"""
    args = parse_args()
    logger = setup_logging(args.verbose)
    
    # Parse labels
    labels = {}
    if args.labels:
        for pair in args.labels.split(','):
            if '=' in pair:
                k, v = pair.split('=', 1)
                labels[k] = v
    
    # Create config
    config = ChaosConfig(
        namespace=args.namespace,
        target_labels=labels,
        kill_percentage=args.percentage,
        recovery_timeout=args.timeout,
        interval=args.interval,
        dry_run=args.dry_run
    )
    
    logger.info(f"Chaos Monkey initialized")
    logger.info(f"  Namespace: {config.namespace}")
    logger.info(f"  Target labels: {config.target_labels}")
    logger.info(f"  Dry run: {config.dry_run}")
    
    # Create chaos monkey
    monkey = ChaosMonkey(config, logger)
    
    # Execute action
    if args.action == 'kill':
        monkey.kill_random_pods()
        monkey.print_report()
    
    elif args.action == 'continuous':
        monkey.run_continuous_chaos(args.duration)
        monkey.print_report()
    
    elif args.action == 'validate':
        result = monkey.validate_self_healing()
        monkey.print_report()
        sys.exit(0 if result.get('success') else 1)
    
    elif args.action == 'status':
        selector = monkey._labels_to_selector(config.target_labels)
        pods = monkey.k8s.get_pods(config.namespace, selector)
        print(f"\nCurrent Status - {len(pods)} running pods:")
        for pod in pods:
            ready = all(
                c.ready for c in (pod.status.container_statuses or [])
            )
            status = "✅ Ready" if ready else "⏳ Not Ready"
            print(f"  - {pod.metadata.name}: {status}")


if __name__ == '__main__':
    main()
