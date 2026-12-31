// Portic: звук через WebAudio вместо пула <audio>. На iOS так нет задержки и лишних декодеров.
$.audio = {
	sounds: {},
	context: null,
	gain: null,

	init: function() {
		var Context = window.AudioContext || window.webkitAudioContext;
		if( !Context ) { return; }
		$.audio.context = new Context();
		$.audio.gain = $.audio.context.createGain();
		$.audio.gain.gain.value = $.mute ? 0 : 0.6;
		$.audio.gain.connect( $.audio.context.destination );

		for( var k in $.definitions.audio ) {
			$.audio.sounds[ k ] = [];
			$.definitions.audio[ k ].params.forEach( function( params ) {
				var binary = atob( jsfxr( params ).split( ',' )[ 1 ] ),
					bytes = new Uint8Array( binary.length );
				for( var i = 0; i < binary.length; i++ ) { bytes[ i ] = binary.charCodeAt( i ); }
				$.audio.context.decodeAudioData( bytes.buffer, function( buffer ) {
					this.push( buffer );
				}.bind( $.audio.sounds[ k ] ), function() {} );
			} );
		}
	},

	// iOS разрешает звук только после касания, а после сворачивания контекст снова остановлен.
	resume: function() {
		var context = $.audio.context;
		if( context && context.state !== 'running' ) { context.resume(); }
	},

	suspend: function() {
		var context = $.audio.context;
		if( context && context.state === 'running' ) { context.suspend(); }
	},

	setMute: function( mute ) {
		if( $.audio.gain ) { $.audio.gain.gain.value = mute ? 0 : 0.6; }
	},

	play: function( name ) {
		var buffers = $.audio.sounds[ name ], context = $.audio.context;
		if( $.mute || !context || context.state !== 'running' || !buffers || !buffers.length ) { return; }
		var source = context.createBufferSource();
		source.buffer = buffers[ Math.floor( Math.random() * buffers.length ) ];
		source.connect( $.audio.gain );
		source.start();
	}
};
