"""
Inventory Service - Demo Application for Azure SRE Agent

This service includes built-in chaos engineering endpoints that allow
deliberate failure injection to demonstrate SRE Agent capabilities.

Chaos Endpoints:
- POST /chaos/memory-leak - Triggers gradual memory consumption
- POST /chaos/cpu-spike - Triggers CPU-intensive operation  
- POST /chaos/slow-response - Simulates slow response times
- POST /chaos/error-rate - Injects random 500 errors
- POST /chaos/reset - Resets all chaos conditions
"""

import os
import time
import random
import logging
import threading
import psutil
from datetime import datetime
from flask import Flask, request, jsonify
from prometheus_client import Counter, Histogram, Gauge, generate_latest, CONTENT_TYPE_LATEST

# ============================================================================
# Application Setup
# ============================================================================

app = Flask(__name__)

# Configure logging
logging.basicConfig(
    level=os.getenv('LOG_LEVEL', 'INFO'),
    format='{"timestamp": "%(asctime)s", "level": "%(levelname)s", "service": "inventory-service", "message": "%(message)s"}'
)
logger = logging.getLogger(__name__)

# ============================================================================
# Prometheus Metrics
# ============================================================================

REQUEST_COUNT = Counter(
    'http_requests_total',
    'Total HTTP requests',
    ['method', 'endpoint', 'status']
)

REQUEST_LATENCY = Histogram(
    'http_request_duration_seconds',
    'HTTP request latency',
    ['method', 'endpoint'],
    buckets=[0.1, 0.25, 0.5, 0.75, 1.0, 2.5, 5.0, 7.5, 10.0]
)

INVENTORY_OPERATIONS = Counter(
    'inventory_operations_total',
    'Inventory operations',
    ['operation', 'status']
)

MEMORY_USAGE = Gauge(
    'app_memory_usage_bytes',
    'Application memory usage'
)

CPU_USAGE = Gauge(
    'app_cpu_usage_percent',
    'Application CPU usage'
)

# ============================================================================
# Chaos Engineering State
# ============================================================================

chaos_state = {
    'memory_leak': False,
    'cpu_spike': False,
    'slow_response': False,
    'slow_response_delay': 0,
    'error_rate': 0,
    'memory_leak_data': []
}

# ============================================================================
# Simulated Inventory Data
# ============================================================================

inventory = {
    'PROD-001': {'name': 'Premium Widget', 'quantity': 100, 'price': 29.99},
    'PROD-002': {'name': 'Deluxe Gadget', 'quantity': 50, 'price': 49.99},
    'PROD-003': {'name': 'Standard Component', 'quantity': 200, 'price': 9.99},
    'PROD-004': {'name': 'Enterprise Module', 'quantity': 25, 'price': 199.99},
    'PROD-005': {'name': 'Basic Unit', 'quantity': 500, 'price': 4.99}
}

reservations = {}

# ============================================================================
# Chaos Simulation Functions
# ============================================================================

def simulate_memory_leak():
    """Background thread to simulate memory leak"""
    while True:
        if chaos_state['memory_leak']:
            # Allocate ~5MB of data
            leak_data = ['MEMORY_LEAK_' + str(i) * 1000 for i in range(5000)]
            chaos_state['memory_leak_data'].append(leak_data)
            logger.warning(f"Memory leak active: {len(chaos_state['memory_leak_data'])} leak blocks allocated")
        time.sleep(1)

def simulate_cpu_spike():
    """Simulate CPU-intensive operation"""
    if chaos_state['cpu_spike']:
        start = time.time()
        # Perform CPU-intensive calculation
        result = 0
        for i in range(10000000):
            result += i ** 0.5
        duration = time.time() - start
        logger.warning(f"CPU spike simulation: {duration:.2f}s of CPU time consumed")
        return duration
    return 0

def check_error_injection():
    """Check if error should be injected based on error rate"""
    if chaos_state['error_rate'] > 0:
        if random.random() < chaos_state['error_rate']:
            logger.error("CHAOS: Injecting random 500 error")
            return True
    return False

def apply_slow_response():
    """Apply artificial delay if slow response is enabled"""
    if chaos_state['slow_response'] and chaos_state['slow_response_delay'] > 0:
        delay = chaos_state['slow_response_delay']
        logger.warning(f"CHAOS: Applying {delay}s delay")
        time.sleep(delay)

# Start memory leak simulation thread
leak_thread = threading.Thread(target=simulate_memory_leak, daemon=True)
leak_thread.start()

# ============================================================================
# Request Middleware
# ============================================================================

@app.before_request
def before_request():
    request.start_time = time.time()

@app.after_request
def after_request(response):
    latency = time.time() - request.start_time
    REQUEST_COUNT.labels(
        method=request.method,
        endpoint=request.endpoint or 'unknown',
        status=response.status_code
    ).inc()
    REQUEST_LATENCY.labels(
        method=request.method,
        endpoint=request.endpoint or 'unknown'
    ).observe(latency)
    
    logger.info(f"Request: {request.method} {request.path} - {response.status_code} - {latency:.3f}s")
    return response

# ============================================================================
# Health Endpoints
# ============================================================================

@app.route('/health', methods=['GET'])
def health():
    memory = psutil.Process().memory_info()
    MEMORY_USAGE.set(memory.rss)
    CPU_USAGE.set(psutil.Process().cpu_percent())
    
    return jsonify({
        'status': 'healthy',
        'timestamp': datetime.utcnow().isoformat(),
        'service': 'inventory-service',
        'memory': {
            'rss_mb': round(memory.rss / 1024 / 1024, 2),
            'vms_mb': round(memory.vms / 1024 / 1024, 2)
        },
        'chaos': {
            'memory_leak': chaos_state['memory_leak'],
            'cpu_spike': chaos_state['cpu_spike'],
            'slow_response': chaos_state['slow_response'],
            'error_rate': chaos_state['error_rate']
        }
    })

@app.route('/ready', methods=['GET'])
def ready():
    return jsonify({'ready': True})

@app.route('/metrics', methods=['GET'])
def metrics():
    return generate_latest(), 200, {'Content-Type': CONTENT_TYPE_LATEST}

# ============================================================================
# Business Endpoints
# ============================================================================

@app.route('/inventory', methods=['GET'])
def list_inventory():
    apply_slow_response()
    if check_error_injection():
        return jsonify({'error': 'Internal server error (chaos injected)'}), 500
    
    return jsonify({
        'items': [
            {'productId': pid, **data} 
            for pid, data in inventory.items()
        ],
        'total': len(inventory)
    })

@app.route('/inventory/<product_id>', methods=['GET'])
def get_inventory(product_id):
    apply_slow_response()
    if check_error_injection():
        return jsonify({'error': 'Internal server error (chaos injected)'}), 500
    
    if product_id not in inventory:
        return jsonify({'error': 'Product not found'}), 404
    
    return jsonify({
        'productId': product_id,
        **inventory[product_id]
    })

@app.route('/inventory/check', methods=['POST'])
def check_inventory():
    """Check if items are available in inventory"""
    apply_slow_response()
    simulate_cpu_spike()
    
    if check_error_injection():
        return jsonify({'error': 'Internal server error (chaos injected)'}), 500
    
    data = request.get_json()
    items = data.get('items', [])
    
    unavailable = []
    for item in items:
        product_id = item.get('productId')
        quantity = item.get('quantity', 1)
        
        if product_id not in inventory:
            unavailable.append({'productId': product_id, 'reason': 'not_found'})
        elif inventory[product_id]['quantity'] < quantity:
            unavailable.append({
                'productId': product_id, 
                'reason': 'insufficient_stock',
                'available': inventory[product_id]['quantity'],
                'requested': quantity
            })
    
    available = len(unavailable) == 0
    INVENTORY_OPERATIONS.labels(operation='check', status='available' if available else 'unavailable').inc()
    
    logger.info(f"Inventory check: {'available' if available else 'unavailable'} for {len(items)} items")
    
    return jsonify({
        'available': available,
        'unavailable': unavailable
    })

@app.route('/inventory/reserve', methods=['POST'])
def reserve_inventory():
    """Reserve inventory for an order"""
    apply_slow_response()
    
    if check_error_injection():
        return jsonify({'error': 'Internal server error (chaos injected)'}), 500
    
    data = request.get_json()
    order_id = data.get('orderId')
    items = data.get('items', [])
    
    # Check and reserve
    reserved_items = []
    for item in items:
        product_id = item.get('productId')
        quantity = item.get('quantity', 1)
        
        if product_id in inventory and inventory[product_id]['quantity'] >= quantity:
            inventory[product_id]['quantity'] -= quantity
            reserved_items.append({
                'productId': product_id,
                'quantity': quantity,
                'reserved': True
            })
    
    reservations[order_id] = reserved_items
    INVENTORY_OPERATIONS.labels(operation='reserve', status='success').inc()
    
    logger.info(f"Inventory reserved for order {order_id}: {len(reserved_items)} items")
    
    return jsonify({
        'orderId': order_id,
        'reserved': reserved_items,
        'timestamp': datetime.utcnow().isoformat()
    })

@app.route('/inventory/release/<order_id>', methods=['POST'])
def release_inventory(order_id):
    """Release reserved inventory"""
    if order_id not in reservations:
        return jsonify({'error': 'Reservation not found'}), 404
    
    for item in reservations[order_id]:
        product_id = item['productId']
        quantity = item['quantity']
        if product_id in inventory:
            inventory[product_id]['quantity'] += quantity
    
    del reservations[order_id]
    INVENTORY_OPERATIONS.labels(operation='release', status='success').inc()
    
    logger.info(f"Inventory released for order {order_id}")
    
    return jsonify({'orderId': order_id, 'released': True})

# ============================================================================
# Chaos Engineering Endpoints
# ============================================================================

@app.route('/chaos/memory-leak', methods=['POST'])
def trigger_memory_leak():
    chaos_state['memory_leak'] = True
    logger.error("CHAOS: Memory leak simulation ACTIVATED")
    return jsonify({
        'chaos': 'memory-leak',
        'status': 'activated',
        'message': 'Memory will grow by ~5MB every second.'
    })

@app.route('/chaos/cpu-spike', methods=['POST'])
def trigger_cpu_spike():
    chaos_state['cpu_spike'] = True
    logger.error("CHAOS: CPU spike simulation ACTIVATED")
    return jsonify({
        'chaos': 'cpu-spike',
        'status': 'activated',
        'message': 'Each request will now consume significant CPU time.'
    })

@app.route('/chaos/slow-response', methods=['POST'])
def trigger_slow_response():
    data = request.get_json() or {}
    delay = data.get('delay', 10)
    
    chaos_state['slow_response'] = True
    chaos_state['slow_response_delay'] = delay
    
    logger.error(f"CHAOS: Slow response simulation ACTIVATED with {delay}s delay")
    return jsonify({
        'chaos': 'slow-response',
        'status': 'activated',
        'delay_seconds': delay,
        'message': f'Each request will be delayed by {delay} seconds.'
    })

@app.route('/chaos/error-rate', methods=['POST'])
def trigger_error_rate():
    data = request.get_json() or {}
    rate = data.get('rate', 0.5)
    
    chaos_state['error_rate'] = rate
    
    logger.error(f"CHAOS: Error injection ACTIVATED at {rate*100}% rate")
    return jsonify({
        'chaos': 'error-rate',
        'status': 'activated',
        'rate': rate,
        'message': f'{rate*100}% of requests will return 500 errors.'
    })

@app.route('/chaos/crash', methods=['POST'])
def trigger_crash():
    logger.error("CHAOS: Application crash TRIGGERED")
    
    def crash():
        time.sleep(1)
        os._exit(1)
    
    threading.Thread(target=crash).start()
    return jsonify({'chaos': 'crash', 'status': 'triggering'})

@app.route('/chaos/reset', methods=['POST'])
def reset_chaos():
    chaos_state['memory_leak'] = False
    chaos_state['cpu_spike'] = False
    chaos_state['slow_response'] = False
    chaos_state['slow_response_delay'] = 0
    chaos_state['error_rate'] = 0
    chaos_state['memory_leak_data'] = []
    
    logger.info("CHAOS: All chaos conditions RESET")
    return jsonify({
        'chaos': 'all',
        'status': 'reset',
        'message': 'All chaos conditions have been deactivated.'
    })

@app.route('/chaos/status', methods=['GET'])
def chaos_status():
    memory = psutil.Process().memory_info()
    return jsonify({
        'chaos': chaos_state,
        'memory': {
            'rss_mb': round(memory.rss / 1024 / 1024, 2),
            'leak_blocks': len(chaos_state['memory_leak_data'])
        }
    })

# ============================================================================
# Main Entry Point
# ============================================================================

if __name__ == '__main__':
    port = int(os.getenv('PORT', 8080))
    logger.info(f"Inventory Service starting on port {port}")
    app.run(host='0.0.0.0', port=port, debug=False)
