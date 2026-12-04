"use client";

import { useState } from "react";
import { MessageCircle } from "lucide-react";
import { useI18n } from "../i18n/LocaleProvider";
import { formatNumber } from "../i18n/core";
import { requestApplePlan } from "./apple-assistant";
import { understandAppleSearch, understandSearchQuestion, type SearchSuggestion } from "./search-assistant";

export function SearchAssistant({ due, cvAdded, disabled, onSearch, onProfile }: {
  due: number;
  cvAdded: boolean;
  disabled: boolean;
  onSearch: (suggestion: SearchSuggestion) => void;
  onProfile: () => void;
}) {
  const { t, language } = useI18n();
  const [input, setInput] = useState("");
  const [previous, setPrevious] = useState<SearchSuggestion>();
  const [turn, setTurn] = useState<{ question: string; reply: ReturnType<typeof understandSearchQuestion>; apple: boolean }>();
  const [asking, setAsking] = useState(false);
  const proposal = turn?.reply.kind === "search" ? turn.reply.filters : undefined;

  return <details className="phone-search-options phone-search-assistant">
    <summary><span className="phone-search-options-heading"><MessageCircle size={17} aria-hidden="true" />{t("Ask Career Finder")}</span></summary>
    <form aria-busy={asking} onSubmit={async event => {
      event.preventDefault();
      const question = input.trim();
      if (!question || disabled || asking) return;
      setInput("");
      setTurn(undefined);
      let reply = understandSearchQuestion(question, previous);
      let apple = false;
      if (reply.kind === "help") {
        setAsking(true);
        const plan = await requestApplePlan(question, language, previous ? JSON.stringify(previous).slice(0, 220) : "");
        if (plan) {
          reply = understandAppleSearch(plan);
          apple = reply.kind !== "help";
        }
        setAsking(false);
      }
      if (reply.kind === "search") setPrevious(reply.filters);
      setTurn({ question, reply, apple });
    }}>
      <label>{t("Ask a question")}<input value={input} onChange={event => setInput(event.target.value)} maxLength={300}
        placeholder={t("Find software engineer jobs in Riyadh")} dir="auto" autoComplete="off" /></label>
      <button type="submit" className="button secondary" disabled={disabled || asking || !input.trim()}>{t(asking ? "Thinking…" : "Ask")}</button>
    </form>
    {turn && <div className="phone-inline-note">
      <strong dir="auto">{turn.question}</strong>
      <div role="status">
        {turn.apple && <small>{t("Apple Intelligence")}</small>}
        {proposal ? <p>{t("Search with these filters?")} <bdi>{proposal.query}</bdi>{proposal.location && <> · <bdi>{proposal.location}</bdi></>}
          {proposal.remoteOnly && <> · {t("Remote jobs only")}</>}</p>
          : <p>{turn.reply.kind === "followups" ? t("Follow-ups due: {0}", [formatNumber(due, language)])
            : turn.reply.kind === "cv" ? t(cvAdded ? "PDF CV added" : "PDF CV needed")
              : t("Try a job title and city, or ask about your CV or follow-ups.")}</p>}
      </div>
      {proposal && <button type="button" className="button secondary" disabled={disabled} onClick={() => onSearch(proposal)}>{t("Search jobs")}</button>}
      {turn.reply.kind === "cv" && <button type="button" className="button secondary" onClick={onProfile}>{t("Open profile")}</button>}
    </div>}
  </details>;
}
