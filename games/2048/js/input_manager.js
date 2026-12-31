// Ввод для Portic: свайп по всему экрану, клавиатура и геймпад.
// Интерфейс (on/emit и события move, restart, keepPlaying) такой же, как у KeyboardInputManager из оригинала.
function InputManager() {
  this.events = {};
  this.listen();
}

InputManager.prototype.on = function (event, callback) {
  (this.events[event] = this.events[event] || []).push(callback);
};

InputManager.prototype.emit = function (event, data) {
  (this.events[event] || []).forEach(function (callback) { callback(data); });
};

InputManager.prototype.listen = function () {
  var self = this;
  var UP = 0, RIGHT = 1, DOWN = 2, LEFT = 3;

  var keys = {
    ArrowUp: UP, ArrowRight: RIGHT, ArrowDown: DOWN, ArrowLeft: LEFT,
    KeyW: UP, KeyD: RIGHT, KeyS: DOWN, KeyA: LEFT
  };
  document.addEventListener("keydown", function (event) {
    if (event.altKey || event.ctrlKey || event.metaKey || event.shiftKey) return;
    if (keys[event.code] === undefined) return;
    event.preventDefault();
    self.emit("move", keys[event.code]);
  });

  document.querySelector(".retry-button").addEventListener("click", function () { self.emit("restart"); });
  document.querySelector(".restart-button").addEventListener("click", function () { self.emit("restart"); });
  document.querySelector(".keep-playing-button").addEventListener("click", function () { self.emit("keepPlaying"); });

  // Ход срабатывает сразу, как палец прошёл порог, а не когда его подняли.
  // Не отрывая палец, можно сделать следующий ход: точка отсчёта сдвигается.
  var THRESHOLD = 28;
  var start = null, activeId = null, armed = true;

  document.addEventListener("pointerdown", function (event) {
    if (activeId !== null || event.target.closest("button")) return;
    activeId = event.pointerId;
    start = { x: event.clientX, y: event.clientY };
    armed = true;
  });
  document.addEventListener("pointermove", function (event) {
    if (event.pointerId !== activeId) return;
    var dx = event.clientX - start.x, dy = event.clientY - start.y;
    if (Math.max(Math.abs(dx), Math.abs(dy)) < THRESHOLD) return;
    var direction = Math.abs(dx) > Math.abs(dy) ? (dx > 0 ? RIGHT : LEFT) : (dy > 0 ? DOWN : UP);
    if (armed || direction !== self.lastSwipe) {
      self.lastSwipe = direction;
      armed = false;
      self.emit("move", direction);
    }
    start = { x: event.clientX, y: event.clientY };
  });
  function finish(event) {
    if (event.pointerId === activeId) { activeId = null; start = null; }
  }
  document.addEventListener("pointerup", finish);
  document.addEventListener("pointercancel", finish);
  document.addEventListener("touchmove", function (event) { event.preventDefault(); }, { passive: false });

  this.listenGamepad(UP, RIGHT, DOWN, LEFT);
};

InputManager.prototype.listenGamepad = function (UP, RIGHT, DOWN, LEFT) {
  if (!navigator.getGamepads) return;
  var self = this, held = null, pressed = {}, running = false;

  function once(pad, index, action) {
    var down = !!(pad.buttons[index] && pad.buttons[index].pressed);
    if (down && !pressed[index]) action();
    pressed[index] = down;
  }

  function poll() {
    var pad = Array.prototype.find.call(navigator.getGamepads(), function (p) { return p && p.connected; });
    if (!pad) { running = false; return; }

    var x = pad.axes[0] || 0, y = pad.axes[1] || 0, direction = null;
    function button(i) { return pad.buttons[i] && pad.buttons[i].pressed; }
    if (button(12) || y < -0.6) direction = UP;
    else if (button(13) || y > 0.6) direction = DOWN;
    else if (button(14) || x < -0.6) direction = LEFT;
    else if (button(15) || x > 0.6) direction = RIGHT;

    if (direction !== null && direction !== held) self.emit("move", direction);
    held = direction;

    // A продолжает или начинает заново, только когда на экране итог партии.
    once(pad, 0, function () {
      var message = document.querySelector(".game-message");
      if (message.classList.contains("game-won")) self.emit("keepPlaying");
      else if (message.classList.contains("game-over")) self.emit("restart");
    });
    requestAnimationFrame(poll);
  }
  function begin() { if (!running) { running = true; requestAnimationFrame(poll); } }
  window.addEventListener("gamepadconnected", begin);
  begin();
};
