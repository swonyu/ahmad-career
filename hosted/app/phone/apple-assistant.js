const channel = 'local-assistant/v1';

/**
 * @typedef {{ action: string, subject: string, location: string, remoteOnly: boolean }} ApplePlan
 * @param {string} question
 * @param {'en' | 'ar'} language
 * @param {string} context
 * @returns {Promise<ApplePlan | null>}
 */
function requestApplePlan(question, language, context) {
    if (!window.crypto?.randomUUID || !question || question.length > 300 || context.length > 220) {
        return Promise.resolve(null);
    }
    const id = window.crypto.randomUUID();
    const origin = window.location.origin;
    return new Promise((resolve) => {
        let acknowledged = false;
        const finish = (plan) => {
            clearTimeout(timer);
            window.removeEventListener('message', receive);
            resolve(plan);
        };
        const receive = (event) => {
            const message = event.data;
            if (event.source !== window || event.origin !== origin || message?.channel !== channel || message.id !== id) return;
            if (message.direction === 'pending' && !acknowledged) {
                acknowledged = true;
                clearTimeout(timer);
                timer = setTimeout(() => finish(null), 15000);
            }
            if (message.direction !== 'result' || !acknowledged) return;
            const { result } = message;
            const valid = result?.engine === 'apple-intelligence' && typeof result.action === 'string'
                && typeof result.subject === 'string' && result.subject.length <= 120
                && typeof result.location === 'string' && result.location.length <= 100
                && typeof result.remoteOnly === 'boolean';
            finish(valid ? result : null);
        };
        let timer = setTimeout(() => finish(null), 450);
        window.addEventListener('message', receive);
        window.postMessage({ channel, id, direction: 'request', question, language, context }, origin);
    });
}

export { requestApplePlan };
