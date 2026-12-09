'use strict';

// ============================================================================
//  CuotaAGY — Mapeo de telemetría de Antigravity → Moods de AgyPet
// ============================================================================

const { getActiveQuotaBuckets } = require('./telemetry');

const DONE_HOLD_MS = 3500;
const LOW_QUOTA_THRESHOLD = 0.15;

const MOOD_LABELS = {
  Idle: 'Listo',
  Sleeping: 'Durmiendo',
  Thinking: 'Pensando',
  Working: 'Editando',
  Terminal: 'Terminal',
  Reading: 'Leyendo',
  Searching: 'Buscando',
  Browsing: 'Navegando',
  Delegating: 'Delegando',
  Multitasking: 'Multitarea',
  Background: '2º plano',
  Typing: 'Escribiendo',
  Alert: 'Confirmar',
  Question: 'Pregunta',
  Done: 'Completado',
  LowUsage: 'Cuota baja',
  QuotaExhausted: 'Sin cuota',
  Error: 'Error',
  Listening: 'Escuchando',
  Speaking: 'Hablando',
};

function classifyTool(toolName) {
  if (!toolName || typeof toolName !== 'string') return null;
  const n = toolName.toLowerCase();
  if (/(^|_)(bash|shell|cmd|powershell|pwsh|terminal|run_command|exec|execute)/.test(n)) {
    return 'Terminal';
  }
  if (/(ask_question|askuser|prompt_user|confirm)/.test(n)) {
    return 'Question';
  }
  if (/(update_steps|todo_write|todowrite)/.test(n)) {
    return 'Thinking';
  }
  if (/(schedule|cron|timer)/.test(n)) {
    return 'Background';
  }
  if (/(subagent|agent|swarm|workflow|delegate|spawn|task|send_message)/.test(n)) {
    return 'Delegating';
  }
  if (/(search|grep|find|ripgrep|websearch|web_search|query)/.test(n)) {
    return 'Searching';
  }
  if (/(browser|fetch|open_url|url|http|crawl|scrape|screenshot|navigate)/.test(n)) {
    return 'Browsing';
  }
  if (/(edit|write|replace|patch|create_file|multi_replace|delete_file|notebook)/.test(n)) {
    return 'Working';
  }
  if (/(read|view|cat|list_dir|glob|ls|inspect|outline)/.test(n)) {
    return 'Reading';
  }
  return 'Working';
}

function analyzeQuota(quota, activeBuckets = null) {
  const buckets = Array.isArray(activeBuckets)
    ? activeBuckets
    : (quota && typeof quota === 'object' ? Object.values(quota) : []);
  if (buckets.length === 0) {
    return { exhausted: false, low: false, minRemaining: 1 };
  }
  let minRemaining = 1;
  let found = false;
  for (const val of buckets) {
    if (val && typeof val.remaining_fraction === 'number' && Number.isFinite(val.remaining_fraction)) {
      found = true;
      if (val.remaining_fraction < minRemaining) {
        minRemaining = val.remaining_fraction;
      }
    }
  }
  if (!found) return { exhausted: false, low: false, minRemaining: 1 };
  return {
    exhausted: minRemaining <= 0.001,
    low: minRemaining > 0.001 && minRemaining <= LOW_QUOTA_THRESHOLD,
    minRemaining,
  };
}

function createMoodTracker() {
  return {
    wasBusy: false,
    doneUntil: 0,
  };
}

function resolveMood({ data, stale, activity, now = Date.now(), tracker = null, settings = null }) {
  const safeData = data && typeof data === 'object' ? data : {};
  const state = stale ? 'idle' : (safeData.agent_state || 'idle');
  const hasConfirm = !stale && safeData.tool_confirmation_pending === true;
  const activeBuckets = getActiveQuotaBuckets(safeData, settings);
  const quotaInfo = analyzeQuota(safeData.quota, activeBuckets);

  const runningSubs = Array.isArray(safeData.subagents)
    ? safeData.subagents.filter((s) => s && s.status === 'running').length
    : 0;
  const taskCount = typeof safeData.task_count === 'number' ? safeData.task_count : 0;
  const pendingInput = typeof safeData.pending_input_count === 'number' ? safeData.pending_input_count : 0;

  const isBusy = !stale && (state === 'working' || state === 'tool_use' || runningSubs > 0);

  if (tracker) {
    if (isBusy) {
      tracker.wasBusy = true;
      tracker.doneUntil = 0;
    } else if (tracker.wasBusy && !stale && state === 'idle' && !hasConfirm) {
      tracker.wasBusy = false;
      tracker.doneUntil = now + DONE_HOLD_MS;
    }
  }

  let mood = 'Idle';
  let orbCount = 3;

  if (stale) {
    mood = 'Sleeping';
  } else if (state === 'error') {
    mood = 'Error';
  } else if (hasConfirm) {
    mood = 'Alert';
  } else if (quotaInfo.exhausted) {
    mood = 'QuotaExhausted';
  } else if (runningSubs >= 2) {
    mood = 'Multitasking';
    orbCount = Math.min(8, Math.max(2, runningSubs + (taskCount > 0 ? 1 : 0)));
  } else if (runningSubs === 1) {
    mood = 'Delegating';
  } else if (state === 'tool_use') {
    mood = (activity && classifyTool(activity.name)) || 'Working';
  } else if (state === 'working') {
    mood = (activity && classifyTool(activity.name)) || 'Thinking';
  } else if (state === 'reviewing') {
    mood = 'Reading';
  } else if (state === 'authenticating' || state === 'initializing') {
    mood = 'Thinking';
  } else if (tracker && now < tracker.doneUntil) {
    mood = 'Done';
  } else if (quotaInfo.low) {
    mood = 'LowUsage';
  } else if (pendingInput > 0) {
    mood = 'Typing';
  } else if (taskCount > 0) {
    mood = 'Background';
  } else {
    mood = 'Idle';
  }

  const lowUsageOverlay = !stale && quotaInfo.low && mood !== 'LowUsage' && mood !== 'QuotaExhausted' && mood !== 'Error';

  return {
    mood,
    label: MOOD_LABELS[mood] || mood,
    orbCount,
    lowUsage: lowUsageOverlay,
    quotaInfo,
  };
}

module.exports = {
  MOOD_LABELS,
  classifyTool,
  analyzeQuota,
  createMoodTracker,
  resolveMood,
};
