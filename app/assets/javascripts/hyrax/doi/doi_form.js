// Behavior for the DOI tab on the deposit form.
// Event-delegated handlers on document so they work whether or not the tab is the visible
// pane at load. A sentinel guards against the IIFE running twice (Turbolinks evaluates
// scripts again on some navigation paths in development), which would otherwise stack
// duplicate listeners and warn once per stacked handler.
(function() {
    if (document.hyraxDoiFormBound) return;
    document.hyraxDoiFormBound = true;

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
