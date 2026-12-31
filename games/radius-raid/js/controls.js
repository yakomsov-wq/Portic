// Portic: управление пальцами и геймпадом.
// Левая половина экрана ведёт корабль, правая целится и стреляет. Стик появляется там, где палец коснулся.
$.controls = {
	RADIUS: 70,
	DEAD: 0.18,
	move: null,
	aim: null,
	tap: null,
	pad: { x: 0, y: 0, ax: 0, ay: 0, firing: 0, held: {} },
	focus: -1,
	source: 'touch',

	point: function( touch ) {
		return { x: touch.clientX / $.scale, y: touch.clientY / $.scale };
	},

	pauseRect: function() {
		return { x: $.cw - $.safe.right - 84, y: $.safe.top + 8, size: 72 };
	},

	start: function( e ) {
		e.preventDefault();
		$.audio.resume();
		$.controls.source = 'touch';
		for( var i = 0; i < e.changedTouches.length; i++ ) {
			var touch = e.changedTouches[ i ], p = $.controls.point( touch );
			if( $.state !== 'play' ) {
				$.controls.press( p.x, p.y );
				continue;
			}
			var pause = $.controls.pauseRect();
			if( $.util.pointInRect( p.x, p.y, pause.x, pause.y, pause.size, pause.size ) ) {
				$.setState( 'pause' );
				return;
			}
			var side = p.x < $.cw / 2 ? 'move' : 'aim';
			if( !$.controls[ side ] ) {
				$.controls[ side ] = { id: touch.identifier, ox: p.x, oy: p.y, x: 0, y: 0 };
			}
		}
	},

	drag: function( e ) {
		e.preventDefault();
		for( var i = 0; i < e.changedTouches.length; i++ ) {
			var touch = e.changedTouches[ i ], p = $.controls.point( touch );
			[ 'move', 'aim' ].forEach( function( side ) {
				var stick = $.controls[ side ];
				if( !stick || stick.id !== touch.identifier ) { return; }
				var dx = p.x - stick.ox, dy = p.y - stick.oy, length = Math.sqrt( dx * dx + dy * dy ), r = $.controls.RADIUS;
				// Палец ушёл дальше радиуса: основание стика едет следом.
				if( length > r ) {
					stick.ox += dx * ( 1 - r / length );
					stick.oy += dy * ( 1 - r / length );
					dx *= r / length;
					dy *= r / length;
				}
				stick.x = dx / r;
				stick.y = dy / r;
			} );
		}
	},

	end: function( e ) {
		e.preventDefault();
		for( var i = 0; i < e.changedTouches.length; i++ ) {
			var id = e.changedTouches[ i ].identifier;
			if( $.controls.move && $.controls.move.id === id ) { $.controls.move = null; }
			if( $.controls.aim && $.controls.aim.id === id ) { $.controls.aim = null; }
		}
	},

	// Нажатие на кнопку меню: курсор ставится в точку касания ровно на один кадр.
	press: function( x, y ) {
		$.controls.tap = { x: x, y: y };
	},

	release: function() {
		$.controls.move = $.controls.aim = null;
	},

	readPad: function() {
		var pads = navigator.getGamepads ? navigator.getGamepads() : [], pad = null, c = $.controls;
		for( var i = 0; i < pads.length; i++ ) { if( pads[ i ] && pads[ i ].connected ) { pad = pads[ i ]; break; } }
		if( !pad ) { c.pad.x = c.pad.y = c.pad.ax = c.pad.ay = c.pad.firing = 0; return; }

		function down( b ) { return !!( pad.buttons[ b ] && pad.buttons[ b ].pressed ); }
		function axis( a ) { var v = pad.axes[ a ] || 0; return Math.abs( v ) < c.DEAD ? 0 : v; }
		function once( name, value ) { var was = c.pad.held[ name ]; c.pad.held[ name ] = value; return value && !was; }

		c.pad.x = axis( 0 ) || ( down( 15 ) - down( 14 ) );
		c.pad.y = axis( 1 ) || ( down( 13 ) - down( 12 ) );
		c.pad.ax = axis( 2 );
		c.pad.ay = axis( 3 );
		c.pad.firing = ( c.pad.ax || c.pad.ay || down( 7 ) ) ? 1 : 0;
		if( c.pad.x || c.pad.y || c.pad.firing || down( 0 ) || down( 9 ) ) { c.source = 'pad'; $.audio.resume(); }

		if( once( 'start', down( 9 ) ) ) {
			if( $.state === 'play' ) { $.setState( 'pause' ); }
			else if( $.state === 'pause' ) { $.lt = Date.now(); $.setState( 'play' ); }
		}
		if( $.state !== 'play' && $.buttons.length ) {
			var next = once( 'down', c.pad.y > 0.5 ), previous = once( 'up', c.pad.y < -0.5 );
			if( next ) { c.focus = ( c.focus + 1 ) % $.buttons.length; }
			if( previous ) { c.focus = ( Math.max( c.focus, 0 ) + $.buttons.length - 1 ) % $.buttons.length; }
			if( once( 'a', down( 0 ) ) ) {
				var button = $.buttons[ Math.max( 0, Math.min( c.focus, $.buttons.length - 1 ) ) ];
				c.press( button.cx, button.cy );
			}
		} else {
			c.pad.held.a = down( 0 );
		}
	},

	// Вызывается в начале каждого кадра.
	update: function() {
		var c = $.controls;
		c.readPad();
		if( $.state !== 'play' ) {
			var focused = c.source === 'pad' && $.buttons[ c.focus ];
			$.mouse.down = c.tap ? 1 : 0;
			$.mouse.sx = c.tap ? c.tap.x : focused ? focused.cx : -1000;
			$.mouse.sy = c.tap ? c.tap.y : focused ? focused.cy : -1000;
			c.tap = null;
			return;
		}
		var stick = c.aim || { x: c.pad.ax, y: c.pad.ay }, length = Math.sqrt( stick.x * stick.x + stick.y * stick.y );
		if( length > c.DEAD ) { $.aim = Math.atan2( stick.y, stick.x ); }
		$.mouse.down = ( c.aim && length > c.DEAD ) || c.pad.firing ? 1 : 0;
	},

	// Вектор движения от -1 до 1 по каждой оси.
	vector: function() {
		var c = $.controls, k = $.keys.state;
		var x = c.move ? c.move.x : c.pad.x || ( k.right - k.left ),
			y = c.move ? c.move.y : c.pad.y || ( k.down - k.up ),
			length = Math.sqrt( x * x + y * y );
		if( length < c.DEAD ) { return { x: 0, y: 0 }; }
		return length > 1 ? { x: x / length, y: y / length } : { x: x, y: y };
	},

	render: function() {
		var c = $.controls, ctx = $.ctxmg, pause = c.pauseRect();
		ctx.fillStyle = 'hsla(0, 0%, 100%, 0.55)';
		ctx.fillRect( pause.x + 25, pause.y + 22, 8, 28 );
		ctx.fillRect( pause.x + 40, pause.y + 22, 8, 28 );
		if( c.source === 'pad' ) { return; }

		[ [ c.move, 0.2 ], [ c.aim, 0.8 ] ].forEach( function( item ) {
			var stick = item[ 0 ],
				ox = stick ? stick.ox : $.cw * item[ 1 ],
				oy = stick ? stick.oy : $.ch - $.safe.bottom - 130;
			$.util.strokeCircle( ctx, ox, oy, c.RADIUS, 'hsla(0, 0%, 100%, ' + ( stick ? 0.3 : 0.12 ) + ')', 2 );
			$.util.fillCircle( ctx, ox + ( stick ? stick.x * c.RADIUS : 0 ), oy + ( stick ? stick.y * c.RADIUS : 0 ), 26, 'hsla(0, 0%, 100%, ' + ( stick ? 0.35 : 0.1 ) + ')' );
		} );
	},

	bind: function() {
		var options = { passive: false };
		window.addEventListener( 'touchstart', $.controls.start, options );
		window.addEventListener( 'touchmove', $.controls.drag, options );
		window.addEventListener( 'touchend', $.controls.end, options );
		window.addEventListener( 'touchcancel', $.controls.end, options );
		// Мышь или трекпад на iPad: в меню работает как палец, в бою курсор служит прицелом.
		window.addEventListener( 'mousedown', function( e ) {
			$.audio.resume();
			var p = $.controls.point( e );
			if( $.state !== 'play' ) { $.controls.press( p.x, p.y ); return; }
			var pause = $.controls.pauseRect();
			if( $.util.pointInRect( p.x, p.y, pause.x, pause.y, pause.size, pause.size ) ) { $.setState( 'pause' ); return; }
			$.controls.aim = { id: 'mouse', ox: 0, oy: 0, x: 0, y: 0 };
			$.controls.mouse( p );
		} );
		window.addEventListener( 'mousemove', function( e ) { if( $.controls.aim && $.controls.aim.id === 'mouse' ) { $.controls.mouse( $.controls.point( e ) ); } } );
		window.addEventListener( 'mouseup', function() { if( $.controls.aim && $.controls.aim.id === 'mouse' ) { $.controls.aim = null; } } );
	},

	mouse: function( p ) {
		var hx = $.hero.x + $.screen.x, hy = $.hero.y + $.screen.y, dx = p.x - hx, dy = p.y - hy, l = Math.sqrt( dx * dx + dy * dy ) || 1;
		var stick = $.controls.aim;
		stick.x = dx / l; stick.y = dy / l; stick.ox = hx; stick.oy = hy;
	}
};
