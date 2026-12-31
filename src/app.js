import express from 'express';
import morgan from 'morgan';
import cors from 'cors';
import helmet from 'helmet';
import rateLimit from 'express-rate-limit';
import session from 'express-session';
import SessionFileStore from 'session-file-store';
import path from 'path';
import { fileURLToPath } from 'url';
import { redactUrl } from './utils/redact.js';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const FileStore = SessionFileStore(session);

const app = express();

// Behind Caddy in both dev and prod - needed so `cookie.secure: 'auto'` can
// tell HTTPS-terminated-at-proxy requests apart from local plain-http runs.
app.set('trust proxy', 1);

app.use(helmet({
  contentSecurityPolicy: {
    directives: {
      defaultSrc: ["'self'"],
      // accounts.google.com/gsi: the "Sign in with Google" button on /login (script, its iframe, styles, calls).
      scriptSrc: ["'self'", "'unsafe-inline'", "https://unpkg.com", "https://accounts.google.com/gsi/client"],
      styleSrc: ["'self'", "'unsafe-inline'", "https://accounts.google.com/gsi/style"],
      imgSrc: ["'self'", "data:"],
      frameSrc: ["https://accounts.google.com/gsi/"],
      connectSrc: ["'self'", process.env.N8N_BASE_URL || "https://n8n.whatsfresh.app", "https://accounts.google.com/gsi/"]
    }
  },
  // Google sign-in needs its popup to report back (helmet's default 'same-origin' cuts it off) and needs to see
  // which site the button is on (helmet's default 'no-referrer' hides it, and Google then rejects the origin).
  crossOriginOpenerPolicy: { policy: 'same-origin-allow-popups' },
  referrerPolicy: { policy: 'strict-origin-when-cross-origin' }
}));
// Static files (icons, vendor JS/CSS) are served ahead of the rate limiter: they are cheap, and counting them used a third
// of the budget. Task 1025: 500 per 15 min ran out while a maker worked through the Data Check (one fix = open the record,
// save, refresh, back = 15-20 requests). 3000 per 15 min (about 3 a second) still stops a runaway script; sign-in has its
// own tight limit (authLimiter in routes/apiRoutes.js).
app.use(express.static(path.join(__dirname, '..', 'public')));
app.use(rateLimit({ windowMs: 15 * 60 * 1000, max: 3000 }));

// Passwords typed into a page address (bots do this) stay out of the request log.
morgan.token('url', (req) => redactUrl(req.originalUrl || req.url));
app.use(morgan('dev', {
  skip: (req) => req.path === '/favicon.ico' || req.path === '/health'
}));

app.use(cors());
app.use(express.json({ limit: '10mb' }));
app.use(express.urlencoded({ extended: true, limit: '10mb' }));

const SESSION_MAX_AGE_MS = 24 * 60 * 60 * 1000;

app.use(session({
  store: new FileStore({
    path: path.join(__dirname, '..', '.sessions'),
    ttl: SESSION_MAX_AGE_MS / 1000,
    logFn: () => {}
  }),
  secret: process.env.SESSION_SECRET || 'change-me-in-production',
  resave: false,
  saveUninitialized: false,
  // 'auto' sets Secure only when the request (or the trusted proxy in front
  // of it) is HTTPS, so local http dev keeps working while prod behind
  // Caddy gets a real Secure cookie.
  cookie: { secure: 'auto', httpOnly: true, maxAge: SESSION_MAX_AGE_MS }
}));

// wf-server used to serve its own landing page here (public/index.html) -
// a separate, independently-built copy of wf-marketing's pitch that never
// got the dedicated /features/*/ pages wf-marketing has. Redirect to the
// real, maintained marketing site instead of serving the stale duplicate.
// 302 (not 301) deliberately - this architecture is still settling
// pre-launch, and a 301 gets aggressively cached by browsers, making it
// hard to walk back later if the domain layout changes again.
app.get('/', (req, res) => {
  res.redirect(302, process.env.MARKETING_URL || 'https://v2-market.whatsfresh.app');
});

// The sign-in forms submit from script. If the script did not run, the browser posts here instead: show the page again.
app.post(['/login', '/register', '/change-password'], (req, res) => res.redirect(303, req.path));

app.get('/health', (req, res) => {
  res.json({ status: 'ok', timestamp: new Date().toISOString() });
});

app.use((err, req, res, next) => {
  if (err instanceof SyntaxError && err.status === 400) {
    return res.status(400).json({ error: 'Invalid JSON payload' });
  }
  console.error(err);
  res.status(err.status || 500).json({ error: err.message || 'Internal Server Error' });
});

export { app };
