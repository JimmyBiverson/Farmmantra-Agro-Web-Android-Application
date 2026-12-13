<script>
    function clearPasswordMatch(form) {
        const name = form.dataset.passwordMatch;
        for (const field of [form.elements.namedItem(name), form.elements.namedItem(name + '_confirmation')]) {
            field.value = '';
            field.type = 'password';
            field.parentElement.querySelector('[data-toggle-password] i')?.classList.replace('fa-eye-slash', 'fa-eye');
        }
        form.querySelector('.password-match-error').classList.add('hidden');
    }

    document.addEventListener('input', function (event) {
        const field = event.target;
        const form = field.form;
        if (!form?.hasAttribute('data-password-match')) return;

        const name = form.dataset.passwordMatch;
        if (field.name === name || field.name === name + '_confirmation') {
            form.querySelector('.password-match-error').classList.add('hidden');
        }
    });

    document.addEventListener('submit', function (event) {
        const form = event.target;
        if (!form.matches('form[data-password-match]')) return;

        const name = form.dataset.passwordMatch;
        const password = form.elements.namedItem(name);
        const confirmation = form.elements.namedItem(name + '_confirmation');
        const matches = password.value === confirmation.value;
        form.querySelector('.password-match-error').classList.toggle('hidden', matches);

        if (!matches) {
            event.preventDefault();
            confirmation.focus();
        }
    });
</script>
