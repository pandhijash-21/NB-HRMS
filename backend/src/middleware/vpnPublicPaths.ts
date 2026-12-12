/**
 * Paths that must remain reachable from VPN / hosting / guest networks.
 * Used by vpnBlock middleware and covered by visitor_public_access tests.
 */
export function isPublicCrmIngressPath(pathname: string): boolean {
  const p = pathname || '';
  if (
    p.startsWith('/api/crm-public') ||
    p.startsWith('/api/crm/public') ||
    p.startsWith('/client-portal') ||
    p.startsWith('/api/client-portal') ||
    p.startsWith('/privacypolicy') ||
    p.startsWith('/termsofservice') ||
    p.startsWith('/terms') ||
    p.startsWith('/contactus') ||
    p.startsWith('/api/contactus') ||
    p.startsWith('/api/contact-us') ||
    p.startsWith('/uploads/crm') ||
    p.includes('/brochure') ||
    // Public visitor desk QR scanner + pass + self-entry pages (Flutter SPA + API).
    p.startsWith('/visitor-scanner') ||
    p.startsWith('/visitor-pass') ||
    p.startsWith('/visitor-entry') ||
    p.startsWith('/api/visitors/public')
  ) {
    return true;
  }
  // Authenticated mount aliases used in older webhook docs / n8n flows
  if (p === '/api/crm/telephony/webhook') return true;
  if (/^\/api\/crm\/campaigns\/[^/]+\/webhook\/?$/.test(p)) return true;
  if (/^\/api\/crm\/webhook\/[^/]+\/?$/.test(p)) return true;
  return false;
}
