const express = require('express');
const cors = require('cors');
const morgan = require('morgan');

const { port } = require('./config');
const healthRouter = require('./routes/health');
const requestInfoRouter = require('./routes/requestInfo');
const ipInfoRouter = require('./routes/ipInfo');
const dnsRouter = require('./routes/dns');
const securityRouter = require('./routes/security');
const perfRouter = require('./routes/perf');
const reportRouter = require('./routes/report');
const checkUrlRouter = require('./routes/checkUrl');

const app = express();

// Honor X-Forwarded-* headers when behind a proxy/load balancer.
app.set('trust proxy', true);

app.use(
  cors({
    origin: '*',
    // TODO: Restrict allowed origins for production deployments.
  })
);

app.use(morgan('tiny'));
app.use(express.json());

app.use('/api', healthRouter);
app.use('/api', requestInfoRouter);
app.use('/api', ipInfoRouter);
app.use('/api', dnsRouter);
app.use('/api', securityRouter);
app.use('/api', perfRouter);
app.use('/api', reportRouter);
app.use('/api', checkUrlRouter);

app.use((err, req, res, next) => {
  console.error('Unhandled error', err);
  if (res.headersSent) {
    return next(err);
  }
  res.status(500).json({ error: 'Internal server error' });
});

app.use((req, res) => {
  res.status(404).json({ error: 'Not found' });
});

app.listen(port, () => {
  console.log(`Client Check server listening on port ${port}`);
});
