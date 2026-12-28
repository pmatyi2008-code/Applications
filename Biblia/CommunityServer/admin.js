"use strict";
const el = id => document.getElementById(id);
let credential = "", offset = 0;
function logout() {
  credential = ""; offset = 0;
  el("rows").replaceChildren(); el("panel").hidden = true; el("login").hidden = false;
  el("message").textContent = ""; el("key").value = "";
}
async function request(action, data = {}) {
  const key = credential;
  try {
    const response = await fetch("/admin/api/" + action, {method:"POST", redirect:"error", headers:{"Content-Type":"application/json", Authorization:"Bearer " + key}, body:JSON.stringify({...data,offset})});
    const result = await response.json();
    if (key !== credential) return;
    if (response.status === 401) logout();
    if (!response.ok) throw Error(result.error);
    el("login").hidden = true; el("panel").hidden = false;
    el("prev").disabled = offset === 0; el("next").disabled = !result.more;
    el("rows").replaceChildren(...result.users.map(row));
    el("message").textContent = action === "edit" ? "Amendment saved." : result.users.length ? "" : "No registered user yet.";
  } catch (error) { el("message").textContent = error.message; }
}
function row(user) {
  const article = document.createElement("article");
  const name = document.createElement("input"), enabled = document.createElement("input");
  name.value = user.name; name.maxLength = 64; enabled.type = "checkbox"; enabled.checked = user.enabled;
  const label = document.createElement("label"), status = document.createElement("label");
  label.append("Appearing name · #" + user.id, name); status.append(enabled, " Active");
  const button = document.createElement("button"); button.textContent = "Save";
  button.onclick = () => request("edit", {id:user.id, name:name.value, enabled:enabled.checked});
  article.append(label,status,button); return article;
}
function parseAdminKey(input) {
  const text = input.trim();
  const labelled = text.match(/^(?:User:\s*admin\s*)?Access key:\s*([A-Za-z0-9_-]{48})$/u);
  if (labelled) return labelled[1];
  return /^[A-Za-z0-9_-]{48}$/.test(text) ? text : "";
}
el("login").onsubmit = event => {
  event.preventDefault();
  credential = parseAdminKey(el("key").value);
  el("key").value = "";
  if (!credential) {
    el("message").textContent = "Insert the 48-character key to the admin-key.txt file on the server or complete file text.";
    return;
  }
  request("list");
};
el("prev").onclick = () => { offset = Math.max(0,offset-50); request("list"); };
el("next").onclick = () => { offset += 50; request("list"); };
el("logout").onclick = logout;
