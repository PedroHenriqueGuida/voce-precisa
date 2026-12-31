const form = document.getElementById("login-form");
const notice = document.getElementById("notice");
const button = form.querySelector("button");

// Quem já tem sessão iniciada vai diretamente para o painel.
if (SB.hasSession()) {
    SB.rpc("me").then(() => location.replace(VP.page.dashboard)).catch(() => {});
}

form.addEventListener("submit", async (event) => {
    event.preventDefault();
    notice.hidden = true;
    const email = form.elements.email.value.trim().toLowerCase();
    const password = form.elements.password.value;
    if (!email || !password) return VP.notice(notice, "Introduza o e-mail e a senha.");

    button.disabled = true;
    button.textContent = "A entrar...";
    try {
        await SB.signIn(email, password);
        await SB.rpc("me");  // confirma que a conta está ativa
        location.href = VP.page.dashboard;
    } catch (error) {
        if (/bloqueada|Conta não encontrada/.test(error.message)) await SB.signOut();
        VP.notice(notice, error.message);
        form.elements.password.value = "";
        button.disabled = false;
        button.textContent = "Entrar";
    }
});
