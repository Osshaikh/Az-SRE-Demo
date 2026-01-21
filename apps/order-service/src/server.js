/**
 * Order Service - Demo Application for Azure SRE Agent
 * 
 * This service includes built-in chaos engineering endpoints that allow
 * deliberate failure injection to demonstrate SRE Agent capabilities.
 * 
 * Chaos Endpoints:
 * - POST /chaos/memory-leak - Triggers gradual memory consumption
 * - POST /chaos/cpu-spike - Triggers CPU-intensive operation
 * - POST /chaos/timeout - Simulates dependency timeout
 * - POST /chaos/crash - Forces application crash
 * - POST /chaos/reset - Resets all chaos conditions
 */

const express = require('express');
const axios = require('axios');
const winston = require('winston');
const promClient = require('prom-client');

const app = express();
app.use(express.json());

// ============================================================================
// Logging Configuration
// ============================================================================

const logger = winston.createLogger({
  level: process.env.LOG_LEVEL || 'info',
  format: winston.format.combine(
    winston.format.timestamp(),
    winston.format.json()
  ),
  defaultMeta: { service: 'order-service', version: '1.0.0' },
  transports: [
    new winston.transports.Console()
  ]
});

// ============================================================================
// Prometheus Metrics
// ============================================================================

const register = new promClient.Registry();
promClient.collectDefaultMetrics({ register });

const httpRequestsTotal = new promClient.Counter({
  name: 'http_requests_total',
  help: 'Total number of HTTP requests',
  labelNames: ['method', 'path', 'status']
});

const httpRequestDuration = new promClient.Histogram({
  name: 'http_request_duration_seconds',
  help: 'HTTP request duration in seconds',
  labelNames: ['method', 'path'],
  buckets: [0.1, 0.3, 0.5, 0.7, 1, 3, 5, 7, 10]
});

const ordersProcessed = new promClient.Counter({
  name: 'orders_processed_total',
  help: 'Total number of orders processed',
  labelNames: ['status']
});

const memoryUsageGauge = new promClient.Gauge({
  name: 'app_memory_usage_bytes',
  help: 'Application memory usage in bytes'
});

register.registerMetric(httpRequestsTotal);
register.registerMetric(httpRequestDuration);
register.registerMetric(ordersProcessed);
register.registerMetric(memoryUsageGauge);

// ============================================================================
// Chaos Engineering State
// ============================================================================

let chaosState = {
  memoryLeak: false,
  cpuSpike: false,
  timeout: false,
  memoryLeakArrays: []
};

// Memory leak simulation - holds references to prevent GC
function simulateMemoryLeak() {
  if (chaosState.memoryLeak) {
    // Allocate ~10MB of data every second
    const leak = new Array(1024 * 1024).fill('MEMORY_LEAK_DATA_' + Date.now());
    chaosState.memoryLeakArrays.push(leak);
    logger.warn('Memory leak simulation active', { 
      allocatedArrays: chaosState.memoryLeakArrays.length,
      estimatedMB: chaosState.memoryLeakArrays.length * 10
    });
  }
}

// CPU spike simulation
function simulateCpuSpike() {
  if (chaosState.cpuSpike) {
    const start = Date.now();
    // Perform CPU-intensive calculation for 2 seconds
    while (Date.now() - start < 2000) {
      Math.sqrt(Math.random() * 999999999);
    }
    logger.warn('CPU spike simulation executed', { durationMs: Date.now() - start });
  }
}

// ============================================================================
// Middleware
// ============================================================================

// Request logging and metrics middleware
app.use((req, res, next) => {
  const start = Date.now();
  
  res.on('finish', () => {
    const duration = (Date.now() - start) / 1000;
    httpRequestsTotal.inc({ method: req.method, path: req.route?.path || req.path, status: res.statusCode });
    httpRequestDuration.observe({ method: req.method, path: req.route?.path || req.path }, duration);
    
    logger.info('Request completed', {
      method: req.method,
      path: req.path,
      status: res.statusCode,
      duration: `${duration.toFixed(3)}s`
    });
  });
  
  next();
});

// ============================================================================
// Health Endpoints
// ============================================================================

app.get('/health', (req, res) => {
  const memoryUsage = process.memoryUsage();
  memoryUsageGauge.set(memoryUsage.heapUsed);
  
  res.json({
    status: 'healthy',
    timestamp: new Date().toISOString(),
    service: 'order-service',
    memory: {
      heapUsed: `${Math.round(memoryUsage.heapUsed / 1024 / 1024)}MB`,
      heapTotal: `${Math.round(memoryUsage.heapTotal / 1024 / 1024)}MB`,
      rss: `${Math.round(memoryUsage.rss / 1024 / 1024)}MB`
    },
    chaos: chaosState
  });
});

app.get('/ready', (req, res) => {
  res.json({ ready: true });
});

app.get('/metrics', async (req, res) => {
  res.set('Content-Type', register.contentType);
  res.end(await register.metrics());
});

// ============================================================================
// Business Endpoints
// ============================================================================

const INVENTORY_SERVICE_URL = process.env.INVENTORY_SERVICE_URL || 'http://inventory-service:8080';

// Create a new order
app.post('/orders', async (req, res) => {
  const orderId = `ORD-${Date.now()}-${Math.random().toString(36).substr(2, 9)}`;
  const { customerId, items } = req.body;
  
  logger.info('Processing new order', { orderId, customerId, itemCount: items?.length });
  
  try {
    // Simulate CPU spike if chaos is enabled
    simulateCpuSpike();
    
    // Check inventory (with timeout simulation)
    const timeout = chaosState.timeout ? 30000 : 5000; // 30s timeout to trigger alerts
    const inventoryCheck = await axios.post(
      `${INVENTORY_SERVICE_URL}/inventory/check`,
      { items },
      { timeout }
    );
    
    if (!inventoryCheck.data.available) {
      ordersProcessed.inc({ status: 'failed' });
      logger.warn('Order failed - inventory unavailable', { orderId });
      return res.status(400).json({
        orderId,
        status: 'failed',
        error: 'Inventory unavailable'
      });
    }
    
    // Reserve inventory
    await axios.post(`${INVENTORY_SERVICE_URL}/inventory/reserve`, { orderId, items });
    
    ordersProcessed.inc({ status: 'success' });
    logger.info('Order created successfully', { orderId });
    
    res.status(201).json({
      orderId,
      status: 'created',
      customerId,
      items,
      createdAt: new Date().toISOString()
    });
    
  } catch (error) {
    ordersProcessed.inc({ status: 'error' });
    logger.error('Order processing failed', { 
      orderId, 
      error: error.message,
      code: error.code
    });
    
    res.status(500).json({
      orderId,
      status: 'error',
      error: error.message
    });
  }
});

// Get order status
app.get('/orders/:orderId', (req, res) => {
  const { orderId } = req.params;
  
  // Simulate some orders
  res.json({
    orderId,
    status: 'completed',
    customerId: 'CUST-123',
    items: [
      { productId: 'PROD-001', quantity: 2, price: 29.99 },
      { productId: 'PROD-002', quantity: 1, price: 49.99 }
    ],
    total: 109.97,
    createdAt: new Date(Date.now() - 3600000).toISOString()
  });
});

// List orders
app.get('/orders', (req, res) => {
  res.json({
    orders: [
      { orderId: 'ORD-001', status: 'completed', total: 109.97 },
      { orderId: 'ORD-002', status: 'processing', total: 54.99 },
      { orderId: 'ORD-003', status: 'pending', total: 199.99 }
    ],
    total: 3
  });
});

// ============================================================================
// Chaos Engineering Endpoints
// ============================================================================

// Trigger memory leak
app.post('/chaos/memory-leak', (req, res) => {
  chaosState.memoryLeak = true;
  logger.error('CHAOS: Memory leak simulation ACTIVATED', { 
    chaosType: 'memory-leak',
    severity: 'high'
  });
  res.json({ 
    chaos: 'memory-leak', 
    status: 'activated',
    message: 'Memory will grow by ~10MB every second. Monitor with /health endpoint.'
  });
});

// Trigger CPU spike
app.post('/chaos/cpu-spike', (req, res) => {
  chaosState.cpuSpike = true;
  logger.error('CHAOS: CPU spike simulation ACTIVATED', { 
    chaosType: 'cpu-spike',
    severity: 'high'
  });
  res.json({ 
    chaos: 'cpu-spike', 
    status: 'activated',
    message: 'Each request will now consume 2 seconds of CPU time.'
  });
});

// Trigger dependency timeout
app.post('/chaos/timeout', (req, res) => {
  chaosState.timeout = true;
  logger.error('CHAOS: Timeout simulation ACTIVATED', { 
    chaosType: 'timeout',
    severity: 'medium'
  });
  res.json({ 
    chaos: 'timeout', 
    status: 'activated',
    message: 'Inventory service calls will timeout after 30 seconds.'
  });
});

// Force crash
app.post('/chaos/crash', (req, res) => {
  logger.error('CHAOS: Application crash TRIGGERED', { 
    chaosType: 'crash',
    severity: 'critical'
  });
  res.json({ chaos: 'crash', status: 'triggering' });
  
  setTimeout(() => {
    throw new Error('CHAOS: Deliberate application crash for SRE demo');
  }, 1000);
});

// Reset all chaos conditions
app.post('/chaos/reset', (req, res) => {
  chaosState = {
    memoryLeak: false,
    cpuSpike: false,
    timeout: false,
    memoryLeakArrays: []
  };
  
  // Force garbage collection if available
  if (global.gc) {
    global.gc();
  }
  
  logger.info('CHAOS: All chaos conditions RESET', { chaosState });
  res.json({ 
    chaos: 'all', 
    status: 'reset',
    message: 'All chaos conditions have been deactivated.'
  });
});

// Get current chaos state
app.get('/chaos/status', (req, res) => {
  const memoryUsage = process.memoryUsage();
  res.json({
    chaos: chaosState,
    memory: {
      heapUsed: `${Math.round(memoryUsage.heapUsed / 1024 / 1024)}MB`,
      leakArrays: chaosState.memoryLeakArrays.length
    }
  });
});

// ============================================================================
// Background Tasks
// ============================================================================

// Memory leak simulation interval
setInterval(simulateMemoryLeak, 1000);

// Memory metrics update
setInterval(() => {
  const memoryUsage = process.memoryUsage();
  memoryUsageGauge.set(memoryUsage.heapUsed);
}, 5000);

// ============================================================================
// Server Startup
// ============================================================================

const PORT = process.env.PORT || 3000;

app.listen(PORT, () => {
  logger.info('Order Service started', { 
    port: PORT,
    nodeVersion: process.version,
    environment: process.env.NODE_ENV || 'development'
  });
});

// Graceful shutdown
process.on('SIGTERM', () => {
  logger.info('SIGTERM received, shutting down gracefully');
  process.exit(0);
});

process.on('uncaughtException', (error) => {
  logger.error('Uncaught exception', { error: error.message, stack: error.stack });
  process.exit(1);
});
