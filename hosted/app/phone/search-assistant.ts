import type { Filters } from "./model";

export type SearchSuggestion = Pick<Filters, "query" | "location" | "remoteOnly">;
type SearchReply = { kind: "search"; filters: SearchSuggestion } | { kind: "followups" | "cv" | "help" };

export function understandSearchQuestion(input: string, previous?: SearchSuggestion): SearchReply {
  const question = input.trim().replace(/[.?!؟]+$/u, "").trim();
  if (!question || question.length > 300 || /[\p{Cc}\p{Cf}]/u.test(question)) return { kind: "help" };
  if (/^(?:how many (?:job )?follow[- ]?ups? are due(?: today)?|كم (?:عدد )?(?:المتابعات المستحقة|متابعة مستحقة)(?: اليوم)?)$/iu.test(question)) {
    return { kind: "followups" };
  }
  if (/^(?:is my (?:cv|r[eé]sum[eé]) ready|show (?:me )?my (?:cv|r[eé]sum[eé])|هل سيرتي الذاتية جاهزة|اعرض سيرتي الذاتية)$/iu.test(question)) {
    return { kind: "cv" };
  }
  if (previous && /^(?:remote only|عن بعد فقط)$/iu.test(question)) {
    return { kind: "search", filters: { ...previous, remoteOnly: true } };
  }
  const onward = /^(?:and in|in|وفي|في)\s+(.+)$/iu.exec(question);
  if (previous && onward && onward[1].length <= 100) {
    return { kind: "search", filters: { ...previous, location: onward[1] } };
  }
  const request = /^(?:find(?: me)?|search for|show(?: me)?|ابحث عن|أبحث عن|اعرض|أرني)\s+(.+)$/iu.exec(question);
  if (!request) return { kind: "help" };
  const fields = request[1].split(/\s+(?:in|في)\s+/iu);
  if (fields.length > 2) return { kind: "help" };
  const role = fields[0].replace(/^(?:وظائف|وظيفة)\s+/u, "").replace(/\s+jobs?$/iu, "").trim();
  const remoteOnly = /^(?:remote|عن بعد)\s+/iu.test(role);
  const query = role.replace(/^(?:remote|عن بعد)\s+/iu, "").trim();
  const location = fields[1]?.trim() ?? "";
  if (!query || query.length > 120 || location.length > 100) return { kind: "help" };
  return { kind: "search", filters: { query, location, remoteOnly } };
}

export function understandAppleSearch(plan: { action: string; subject: string; location: string; remoteOnly: boolean }): SearchReply {
  if (plan.action === "followups") return { kind: "followups" };
  if (plan.action === "cv") return { kind: "cv" };
  const query = plan.subject.trim();
  const location = plan.location.trim();
  if (plan.action !== "search" || !query || query.length > 120 || location.length > 100
    || /[\p{Cc}\p{Cf}]/u.test(query + location)) return { kind: "help" };
  return { kind: "search", filters: { query, location, remoteOnly: plan.remoteOnly } };
}
