// Portic: сохранения в localStorage. Ошибки чтения не должны ломать игру.
const PREFIX = 'breaklock.'

export default {
  get (key) {
    try { return JSON.parse(localStorage.getItem(PREFIX + key)) } catch (e) { return null }
  },
  set (key, value) {
    try { localStorage.setItem(PREFIX + key, JSON.stringify(value)) } catch (e) {}
  },
  remove (key) {
    try { localStorage.removeItem(PREFIX + key) } catch (e) {}
  }
}
