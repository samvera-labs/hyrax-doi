// Behavior for the DOI tab on the deposit form.
// Event-delegated handlers on document so they work whether or not the tab is the visible
// pane at load. A sentinel guards against the IIFE running twice (Turbolinks evaluates
// scripts again on some navigation paths in development), which would otherwise stack
// duplicate listeners and mint a DOI once per stacked handler.
(function() {
    if (document.hyraxDoiFormBound) return;
    document.hyraxDoiFormBound = true;

    function csrfToken() {
        var meta = document.querySelector('meta[name="csrf-token"]');
        return meta ? meta.getAttribute('content') : '';
    }

    function setStatus(container, message, isError, selector) {
        var status = container.querySelector(selector || '[data-doi-status]');
        if (!status) return;
        status.textContent = message || '';
        status.classList.toggle('text-danger', !!isError);
    }

    // Hydra-editor renders every field as a <ul class="listing"> of inputs sharing a
    // `.{param_key}_{field}` wrapper class. Only the first input is filled: adding rows
    // would mean driving Hyrax's own add-row handler, and the depositor can add more.
    function fillField(paramKey, field, values) {
        var wrapper = document.querySelector('.' + paramKey + '_' + field);
        if (!wrapper) return false;
        var input = wrapper.querySelector('input.multi-text-field, textarea.multi-text-field');
        if (!input) return false;
        var value = Array.isArray(values) ? values[0] : values;
        if (value === undefined || value === null || value === '') return false;
        input.value = value;
        // Hyrax and any autocomplete bound to the field listen for change, not assignment.
        input.dispatchEvent(new Event('change', { bubbles: true }));
        return true;
    }

    // Reserves an identifier at DataCite. The button does not re-enable on success -- a
    // second click would reserve a second DOI.
    document.addEventListener('click', function(event) {
        var button = event.target.closest('[data-doi-draft-button]');
        if (!button) return;
        event.preventDefault();

        var container = button.closest('[data-doi-tab]');
        if (!container) return;
        var input = container.querySelector('[data-doi-input]');

        button.disabled = true;
        setStatus(container, button.getAttribute('data-doi-working'), false);

        fetch(button.getAttribute('data-doi-url'), {
            method: 'POST',
            credentials: 'same-origin',
            headers: {
                'X-CSRF-Token': csrfToken(),
                'Accept': 'application/json'
            }
        }).then(function(response) {
            return response.json().then(function(body) {
                return { ok: response.ok, body: body };
            });
        }).then(function(result) {
            if (!result.ok) {
                button.disabled = false;
                setStatus(container, result.body.error, true);
                return;
            }
            // The reserved-DOI field lives beside the button; the existing-DOI input is in a
            // panel the depositor is not looking at, so filling that one silently loses the
            // identifier. Reveal the field and say the DOI either way.
            var reserved = container.querySelector('[data-doi-reserved]');
            var target = container.querySelector('[data-doi-reserved-input]') || input;

            if (target) target.value = result.body.doi;
            if (reserved) reserved.hidden = false;
            var intent = container.querySelector('[data-doi-reserved-intent]');
            if (intent) intent.disabled = false;
            setStatus(container, result.body.doi, false);
        }).catch(function() {
            button.disabled = false;
            setStatus(container, button.getAttribute('data-doi-error'), true);
        });
    });

    // Copies the reserved DOI, which is the reason a depositor reserves one before saving --
    // it goes into a document they are about to upload. navigator.clipboard is unavailable
    // outside a secure context, so fall back to selecting the text for a manual copy.
    document.addEventListener('click', function(event) {
        var button = event.target.closest('[data-doi-copy-button]');
        if (!button) return;
        event.preventDefault();

        var container = button.closest('[data-doi-reserved]');
        if (!container) return;
        var field = container.querySelector('[data-doi-reserved-input]');
        if (!field || !field.value) return;

        function confirmCopied() {
            var label = button.textContent;
            button.textContent = button.getAttribute('data-doi-copied');
            window.setTimeout(function() { button.textContent = label; }, 2000);
        }

        if (navigator.clipboard && navigator.clipboard.writeText) {
            navigator.clipboard.writeText(field.value).then(confirmCopied, function() {
                field.select();
            });
        } else {
            field.select();
            confirmCopied();
        }
    });

    // Fills the form from an existing DOI's published metadata. This overwrites whatever
    // the depositor has typed, so it confirms first.
    document.addEventListener('click', function(event) {
        var button = event.target.closest('[data-doi-autofill-button]');
        if (!button) return;
        event.preventDefault();

        var container = button.closest('[data-doi-tab]');
        if (!container) return;
        var STATUS = '[data-doi-autofill-status]';

        var input = container.querySelector('[data-doi-input]');
        var doi = input ? input.value.trim() : '';
        if (!doi) {
            setStatus(container, button.getAttribute('data-doi-missing'), true, STATUS);
            return;
        }
        if (!window.confirm(button.getAttribute('data-doi-confirm'))) return;

        var paramKey = button.getAttribute('data-doi-param-key');
        button.disabled = true;
        setStatus(container, button.getAttribute('data-doi-working'), false, STATUS);

        var url = button.getAttribute('data-doi-url') + '?doi=' + encodeURIComponent(doi);
        fetch(url, {
            credentials: 'same-origin',
            headers: { 'Accept': 'application/json' }
        }).then(function(response) {
            return response.json().then(function(body) {
                return { ok: response.ok, body: body };
            });
        }).then(function(result) {
            button.disabled = false;
            if (!result.ok) {
                setStatus(container, result.body.error, true, STATUS);
                return;
            }
            var attributes = result.body.attributes || {};
            var filled = Object.keys(attributes).filter(function(field) {
                return fillField(paramKey, field, attributes[field]);
            });
            // A DOI can resolve to metadata whose fields this work type does not have, so
            // say so rather than leaving the form apparently unchanged for no reason.
            if (filled.length) {
                setStatus(container, '', false, STATUS);
            } else {
                setStatus(container, button.getAttribute('data-doi-empty'), true, STATUS);
            }
        }).catch(function() {
            button.disabled = false;
            setStatus(container, button.getAttribute('data-doi-error'), true, STATUS);
        });
    });

    // A reserved DOI is a draft, so replacing it is allowed, but the reservation is then
    // left unused. Confirms first, in the two ways that happens.
    function confirmReplacing(container, reserved) {
        var template = container.getAttribute('data-doi-replace-reserved-warning') || '';
        return window.confirm(template.replace('%{doi}', reserved));
    }

    function sameDoi(a, b) {
        return a.trim().toLowerCase() === b.trim().toLowerCase();
    }

    // A DOI reserved on this form is dropped when the work records an existing DOI instead,
    // whatever is typed, so the warning comes when that mode is chosen.
    document.addEventListener('change', function(event) {
        var radio = event.target.closest('#doi_mode_existing');
        if (!radio || !radio.checked) return;
        var container = radio.closest('[data-doi-tab]');
        var reservedInput = container && container.querySelector('[data-doi-reserved-input]');
        if (!reservedInput || !reservedInput.value) return;
        if (confirmReplacing(container, reservedInput.value)) return;

        var mint = container.querySelector('#doi_mode_mint');
        if (mint) mint.checked = true;
    });

    // A draft the work already holds is replaced by entering another DOI in its place.
    // Clearing the field is not a replacement: saving restores the work's recorded DOI.
    document.addEventListener('focusin', function(event) {
        var input = event.target.closest('[data-doi-input]');
        if (input) input.setAttribute('data-doi-previous', input.value);
    });

    document.addEventListener('change', function(event) {
        var input = event.target.closest('[data-doi-input]');
        if (!input) return;
        var container = input.closest('[data-doi-tab]');
        var reserved = input.getAttribute('data-doi-reserved-draft');
        if (!container || !reserved) return;

        var previous = input.getAttribute('data-doi-previous') || '';
        var value = input.value.trim();
        if (!value || sameDoi(value, reserved) || sameDoi(value, previous)) return;
        if (previous && !sameDoi(previous, reserved)) return;

        if (confirmReplacing(container, reserved)) {
            input.setAttribute('data-doi-previous', input.value);
        } else {
            input.value = reserved;
        }
    });

    // Warn before saving a work whose DOI is meant to reach a state DataCite validates
    // while fields it requires are blank. Drafts need no metadata, so they are exempt.
    document.addEventListener('click', function(event) {
        var submit = event.target.closest('#with_files_submit');
        if (!submit) return;

        var container = document.querySelector('[data-doi-tab]');
        if (!container) return;

        // A status radio stays checked after the depositor switches to another mode.
        var mode = container.querySelector('.doi-mode__radio:checked');
        if (!mode || mode.value !== 'mint') return;

        var checked = container.querySelector('[data-doi-status-radio]:checked');
        if (!checked || ['registered', 'findable'].indexOf(checked.value) < 0) return;

        var fields;
        try {
            fields = JSON.parse(container.getAttribute('data-doi-required-fields') || '[]');
        } catch (e) {
            return;
        }

        var missing = fields.filter(function(field) {
            var input = document.querySelector(field.selector + ' .form-control');
            // A field absent from the DOM is not a field the depositor left blank.
            return input && input.value.trim() === '';
        }).map(function(field) {
            return field.label;
        });
        if (missing.length === 0) return;

        var template = container.getAttribute('data-doi-missing-warning') || '';
        if (!window.confirm(template.replace('%{fields}', missing.join(', ')))) {
            event.preventDefault();
            event.stopImmediatePropagation();
        }
    });
})();
