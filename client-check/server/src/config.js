const DEFAULT_PORT = 4000;

function resolvePort() {
  const envPort = Number(process.env.PORT);
  if (!Number.isNaN(envPort) && envPort > 0) {
    return envPort;
  }
  return DEFAULT_PORT;
}

module.exports = {
  port: resolvePort(),
  DEFAULT_PORT,
};
