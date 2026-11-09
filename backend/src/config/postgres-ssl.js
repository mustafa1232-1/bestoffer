function normalizePem(value) {
  return String(value || "").trim().replace(/\\n/g, "\n");
}

export function isRailwayPrivatePostgresUrl(connectionString) {
  try {
    const host = new URL(String(connectionString || "")).hostname.toLowerCase();
    return host.endsWith(".railway.internal");
  } catch (_) {
    return false;
  }
}

/**
 * Railway private networking is already encrypted with WireGuard. PostgreSQL's
 * generated certificate is not rooted in the operating-system trust store, so
 * accepting it with rejectUnauthorized=false would only provide encryption,
 * not server authentication. Keep private traffic on the authenticated mesh;
 * require an explicit CA for every public production database connection.
 */
export function postgresSslOptions(connectionString, { isProduction, ca } = {}) {
  if (!isProduction) return false;
  if (isRailwayPrivatePostgresUrl(connectionString)) return false;

  const trustedCa = normalizePem(ca || process.env.DATABASE_CA_CERT);
  if (!trustedCa) {
    throw new Error("DATABASE_CA_CERT_REQUIRED_FOR_PUBLIC_POSTGRES");
  }
  return { ca: trustedCa, rejectUnauthorized: true };
}
