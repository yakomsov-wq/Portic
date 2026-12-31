import ExtenderCtrl from '../extender/extender.ctrl';
import OptionCtrl from '../option/option.ctrl';
import SelectorCtrl from '../selector/selector.ctrl';
import store from '../../utils/store';
import config from '../../config';
import dom from '../../utils/dom';
import airportText from '../../utils/airportText';

require('./menu.scss');

/**
 * Menu Controller
 * Where all the magic starts!
 * The welcoming screen with all the different settings
 * to know what game to sart.
 */
class MenuCtrl {
  /**
   * ¯\_(ツ)_/¯
   */
  constructor(onStart) {
    this.onStart = onStart;
    this.setupTemplate();
  }

  /**
   * Build template of the controller
   * @return {DOMElement}
   */
  setupTemplate() {
    let title = dom.create(
        'h1',
        '-wrap highlight unselectable',
        '#@name_app'
      ),
      intro = dom.create(
        'p',
        'menu-intro',
        '#@description'
      );
    this.title = title;
    this.typeHelpEl = dom.create('p', {}, 'Future info about the challenge');
    this.btnStarlEl = dom.create('button', 'action-btn', '#@button_start');

    airportText(title, '#@name_app');

    let instructions = new ExtenderCtrl(
      '#@button_instructions',
      document.getElementById('instructions-template')
    );
    instructions.init();

    // Options
    const last = store.get('settings') || {};
    const difficulty = last.difficulty || config.GAME.DIFFICULTY.EASY;
    const type = last.type || config.GAME.TYPE.PRACTICE;
    this.difficultyOption = new OptionCtrl([
      { value: config.GAME.DIFFICULTY.EASY, label: '#@button_easy', default: difficulty === config.GAME.DIFFICULTY.EASY },
      { value: config.GAME.DIFFICULTY.MEDIUM, label: '#@button_medium', default: difficulty === config.GAME.DIFFICULTY.MEDIUM },
      { value: config.GAME.DIFFICULTY.HARD, label: '#@button_hard', default: difficulty === config.GAME.DIFFICULTY.HARD }
    ]);

    this.typeSelector = new SelectorCtrl([
      {
        value: config.GAME.TYPE.PRACTICE,
        label: '#@mode_practice',
        description: '#@mode_practice_description',
        default: type === config.GAME.TYPE.PRACTICE
      },
      {
        value: config.GAME.TYPE.CHALLENGE,
        label: '#@mode_challenge',
        description: '#@mode_challenge_description',
        default: type === config.GAME.TYPE.CHALLENGE
      },
      {
        value: config.GAME.TYPE.COUNTDOWN,
        label: '#@mode_countdown',
        description: '#@mode_countdown_description',
        default: type === config.GAME.TYPE.COUNTDOWN
      }
    ]);
    this.el = dom.create('div', 'menu-layout view', [
      dom.create('div', 'view-bloc menu-layout-instructions', [
        dom.create('div', 'ui-row', [
          title,
        ]),
        intro,
        instructions.el
      ]),
      dom.create('div', 'view-bloc menu-layout-form', [
        this.difficultyOption.el,
        this.typeSelector.el,
        this.typeHelpEl,
        this.btnStarlEl
      ])
    ]);
    return this.el;
  }

  /**
   * Set up listeners
   */
  init() {
    this.typeSelector.init();
    this.typeSelector.onSelect(this.typeChange.bind(this));
    this.btnStarlEl.addEventListener('click', this.start.bind(this));
  }

  /**
   * Start a new game by calling the callback
   * provided in the controller.
   */
  start() {
    const type = this.typeSelector.getValue();
    const difficulty = this.difficultyOption.getValue();
    store.set('settings', { type, difficulty });
    this.onStart(type, difficulty);
  }

  /**
   * Selector for new type
   * @param  {object} type New selected type
   */
  typeChange(type) {
    this.typeHelpEl.textContent = type.description;
  }
}

export default MenuCtrl;
