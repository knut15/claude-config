// Error-reporter port and adapters. Copy the parts you need into the project's layers and rename to its conventions.

// ---- application/ports/error-reporter.ts (no SDK imports) ----
export type ErrorLevel = "warning" | "error" | "fatal";
export interface ErrorContext {
  feature: string;                       // e.g. "checkout"
  operation?: string;                    // use case / handler name
  level?: ErrorLevel;
  tags?: Record<string, string | number | boolean>; // internal ids and codes only, no personal data
}
export interface ErrorReporter {
  report(error: unknown, context: ErrorContext): void;
  setUser(userId: string | null): void;  // internal id only, never e-mail or phone
  addBreadcrumb(message: string, category: string): void;
}

// ---- test doubles (application or test utils) ----
export class InMemoryErrorReporter implements ErrorReporter {
  readonly reports: Array<{ error: unknown; context: ErrorContext }> = [];
  readonly breadcrumbs: Array<{ message: string; category: string }> = [];
  userId: string | null = null;
  report(error: unknown, context: ErrorContext) { this.reports.push({ error, context }); }
  setUser(userId: string | null) { this.userId = userId; }
  addBreadcrumb(message: string, category: string) { this.breadcrumbs.push({ message, category }); }
}
export const noopErrorReporter: ErrorReporter = { report() {}, setUser() {}, addBreadcrumb() {} };

// ---- infrastructure/adapters/sentry-error-reporter.ts (the only place that imports the SDK besides entry files) ----
// import * as Sentry from "@sentry/nextjs";   // or "@sentry/react-native" / "@sentry/node"
type SentryLike = {
  captureException(error: unknown, hint?: { level?: ErrorLevel; tags?: ErrorContext["tags"] & { feature: string; operation?: string } }): string;
  setUser(user: { id: string } | null): void;
  addBreadcrumb(breadcrumb: { message: string; category: string }): void;
};
export class SentryErrorReporter implements ErrorReporter {
  private readonly sentry: SentryLike;
  constructor(sentry: SentryLike) { this.sentry = sentry; }
  report(error: unknown, context: ErrorContext) {
    this.sentry.captureException(error, {
      level: context.level ?? "error",
      tags: { ...context.tags, feature: context.feature, ...(context.operation ? { operation: context.operation } : {}) },
    });
  }
  setUser(userId: string | null) { this.sentry.setUser(userId ? { id: userId } : null); }
  addBreadcrumb(message: string, category: string) { this.sentry.addBreadcrumb({ message, category }); }
}

// ---- infrastructure/sentry/scrub.ts (shared beforeSend / beforeBreadcrumb; plain object types keep it SDK-free and testable) ----
const SENSITIVE_KEY = /pass(word)?|secret|token|authorization|cookie|session|api[-_]?key|email|phone|ssn|card|cvc|iban/i;
const EMAIL = /[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}/gi;
const BEARER = /\b(bearer|token)\s+[A-Za-z0-9._~+/=-]{8,}/gi;
const QUERY_SECRET = /([?&](?:token|code|key|password|email|session)[^=&]*=)[^&#\s]*/gi;

export function scrubValue(value: unknown, depth = 0): unknown {
  if (depth > 8) return "[depth]";
  if (typeof value === "string") return value.replace(EMAIL, "[email]").replace(BEARER, "$1 [token]").replace(QUERY_SECRET, "$1[filtered]");
  if (Array.isArray(value)) return value.map((v) => scrubValue(v, depth + 1));
  if (value && typeof value === "object") {
    return Object.fromEntries(Object.entries(value as Record<string, unknown>).map(([k, v]) =>
      [k, SENSITIVE_KEY.test(k) ? "[filtered]" : scrubValue(v, depth + 1)]));
  }
  return value;
}

type EventLike = { user?: { id?: string | number; [k: string]: unknown }; request?: Record<string, unknown>; [k: string]: unknown };
export function scrubEvent<T extends EventLike>(event: T): T {
  const user = event.user?.id !== undefined ? { id: String(event.user.id) } : undefined;
  const request = event.request ? { ...event.request, cookies: undefined, headers: undefined, data: "[filtered]" } : undefined;
  return { ...(scrubValue({ ...event, user: undefined, request: undefined }) as T), ...(user ? { user } : {}), ...(request ? { request: scrubValue(request) } : {}) } as T;
}
export function scrubBreadcrumb<T extends { message?: string; data?: Record<string, unknown> }>(crumb: T): T | null {
  return { ...crumb, message: crumb.message ? (scrubValue(crumb.message) as string) : crumb.message, data: crumb.data ? (scrubValue(crumb.data) as Record<string, unknown>) : crumb.data };
}
