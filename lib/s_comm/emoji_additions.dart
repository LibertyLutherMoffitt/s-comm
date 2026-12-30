// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// Written by scripts/s-comm-emoji-additions.py from emojibase-data. Run it
// again rather than editing this. The names and keywords are emojibase's
// (https://emojibase.dev, MIT licence, Copyright (c) 2017-2019 Miles Johnson).

import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';

/// The emojis that emoji_picker_flutter's set leaves out, up to Unicode
/// 16: each one's category, the emoji it goes after (null for
/// the first) and the emoji itself.
const sCommEmojiAdditions = <(Category, String?, Emoji)>[
  (
    Category.SMILEYS,
    '😙',
    Emoji(
      '🥲',
      'smiling face with tear | face | glad | grateful | happy | joy | pain | proud | relieved | smile | smiley | smiling | tear | touched',
    ),
  ),
  (
    Category.SMILEYS,
    '🫥',
    Emoji(
      '😶‍🌫️',
      'face in clouds | absentminded | clouds | face | fog | head | in clouds',
    ),
  ),
  (
    Category.SMILEYS,
    '😬',
    Emoji(
      '😮‍💨',
      'face exhaling | blow | blowing | exhale | exhaling | exhausted | face | gasp | groan | relief | sigh | smiley | smoke | whisper | whistle',
    ),
  ),
  (
    Category.SMILEYS,
    '🤥',
    Emoji(
      '🫨',
      'shaking face | crazy | daze | earthquake | face | omg | panic | shaking | shock | surprise | vibrate | whoa | wow',
    ),
  ),
  (
    Category.SMILEYS,
    '🫨',
    Emoji(
      '🙂‍↔️',
      'head shaking horizontally | head | horizontally | no | shake | shaking',
    ),
  ),
  (
    Category.SMILEYS,
    '🙂‍↔️',
    Emoji(
      '🙂‍↕️',
      'head shaking vertically | head | nod | shaking | vertically | yes',
    ),
  ),
  (
    Category.SMILEYS,
    '😴',
    Emoji(
      '🫩',
      'face with bags under eyes | bags | bored | exhausted | eyes | face | fatigued | late | sleepy | tired | weary | face with eye bags',
    ),
  ),
  (
    Category.SMILEYS,
    '🥳',
    Emoji(
      '🥸',
      'disguised face | disguise | eyebrow | face | glasses | incognito | moustache | mustache | nose | person | spy | tache | tash | disguised',
    ),
  ),
  (
    Category.SMILEYS,
    '😫',
    Emoji(
      '🥱',
      'yawning face | bedtime | bored | face | goodnight | nap | night | sleep | sleepy | tired | whatever | yawn | yawning | zzz',
    ),
  ),
  (
    Category.SMILEYS,
    '❤️‍🔥',
    Emoji(
      '❤️‍🩹',
      'mending heart | healthier | heart | improving | mending | recovering | recuperating | well',
    ),
  ),
  (
    Category.SMILEYS,
    '❤️',
    Emoji(
      '🩷',
      'pink heart | 143 | adorable | cute | emotion | heart | ily | like | love | pink | special | sweet',
    ),
  ),
  (
    Category.SMILEYS,
    '💙',
    Emoji(
      '🩵',
      'light blue heart | 143 | blue | cute | cyan | emotion | heart | ily | light | like | love | sky | special | teal',
    ),
  ),
  (Category.SMILEYS, '💜', Emoji('🤎', 'brown heart | 143 | brown | heart')),
  (
    Category.SMILEYS,
    '🖤',
    Emoji(
      '🩶',
      'grey heart | 143 | emotion | gray | grey | heart | ily | love | silver | slate | special | gray heart',
    ),
  ),
  (Category.SMILEYS, '🩶', Emoji('🤍', 'white heart | 143 | heart | white')),
  (
    Category.SMILEYS,
    '👁️‍🗨️',
    Emoji(
      '🗨️',
      'left speech bubble | balloon | bubble | dialog | left | speech',
    ),
  ),
  (
    Category.SMILEYS,
    '🫴',
    Emoji(
      '🫷',
      'leftwards pushing hand | block | five | halt | hand | high | hold | leftward | leftwards | pause | push | pushing | refuse | slap | stop | wait',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '🫷',
    Emoji(
      '🫸',
      'rightwards pushing hand | block | five | halt | hand | high | hold | pause | push | pushing | refuse | rightward | rightwards | slap | stop | wait',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '💪',
    Emoji(
      '🦾',
      'mechanical arm | accessibility | arm | mechanical | prosthetic',
    ),
  ),
  (
    Category.SMILEYS,
    '🦾',
    Emoji(
      '🦿',
      'mechanical leg | accessibility | leg | mechanical | prosthetic',
    ),
  ),
  (
    Category.SMILEYS,
    '👂',
    Emoji(
      '🦻',
      'ear with hearing aid | accessibility | aid | ear | hard | hearing | hearing aid',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '🧠',
    Emoji(
      '🫀',
      'anatomical heart | anatomical | beat | cardiology | heart | heartbeat | organ | pulse | real | red',
    ),
  ),
  (
    Category.SMILEYS,
    '🫀',
    Emoji(
      '🫁',
      'lungs | breath | breathe | exhalation | inhalation | lung | organ | respiration',
    ),
  ),
  (
    Category.SMILEYS,
    '🧔',
    Emoji(
      '🧔‍♂️',
      'man: beard | beard | bearded | man | whiskers | man beard | man bearded',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '🧔‍♂️',
    Emoji(
      '🧔‍♀️',
      'woman: beard | beard | bearded | whiskers | woman | woman beard | woman bearded',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '👩‍🦰',
    Emoji(
      '🧑‍🦰',
      'person: red hair | adult | person | red hair | person red hair | red haired',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '👩‍🦱',
    Emoji(
      '🧑‍🦱',
      'person: curly hair | adult | curly hair | person | person curly hair | curly haired',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '👩‍🦳',
    Emoji(
      '🧑‍🦳',
      'person: white hair | adult | person | white hair | person white hair | white haired',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '👩‍🦲',
    Emoji(
      '🧑‍🦲',
      'person: bald | adult | bald | person | person bald',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '👱‍♀️',
    Emoji(
      '👱‍♂️',
      'man: blond hair | blond | blond-haired | hair | man | man blond hair | blond haired man | man blond haired',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '👵',
    Emoji(
      '🙍',
      'person frowning | annoyed | disappointed | disgruntled | disturbed | frown | frowning | frustrated | gesture | irritated | person | upset | frowning person',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '🙍‍♀️',
    Emoji(
      '🙎',
      'person pouting | disappointed | downtrodden | frown | grimace | person | pouting | scowl | sulk | upset | whine | pouting face',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '🙎‍♀️',
    Emoji(
      '🙅',
      'person gesturing no | no | forbidden | gesture | hand | not | person | prohibit | no good',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '🙅‍♀️',
    Emoji(
      '🙆',
      'person gesturing ok | ok | exercise | gesture | gesturing | hand | omg | person | ok person | all good',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '🙆‍♀️',
    Emoji(
      '💁',
      'person tipping hand | fetch | flick | flip | gossip | hand | person | sarcasm | sarcastic | sassy | seriously | tipping | whatever | information desk person | tipping hand person',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '💁‍♀️',
    Emoji(
      '🙋',
      'person raising hand | gesture | hand | here | know | me | person | pick | question | raise | raising | raising hand',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '🙋‍♀️',
    Emoji(
      '🧏',
      'deaf person | accessibility | deaf | ear | gesture | hear | person',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '🧏',
    Emoji(
      '🧏‍♂️',
      'deaf man | accessibility | deaf | ear | gesture | hear | man',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '🧏‍♂️',
    Emoji(
      '🧏‍♀️',
      'deaf woman | accessibility | deaf | ear | gesture | hear | woman',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '🧏‍♀️',
    Emoji(
      '🙇',
      'person bowing | apology | ask | beg | bow | bowing | favor | forgive | gesture | meditate | meditation | person | pity | regret | sorry',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '🙇‍♀️',
    Emoji(
      '🤦',
      'person facepalming | again | bewilder | disbelief | exasperation | facepalm | no | not | oh | omg | person | shock | smh',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '🤦‍♀️',
    Emoji(
      '🤷',
      'person shrugging | doubt | dunno | guess | idk | ignorance | indifference | knows | maybe | person | shrug | shrugging | whatever | who',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '🤷‍♀️',
    Emoji(
      '🧑‍⚕️',
      'health worker | doctor | health | healthcare | nurse | therapist | worker',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '👩‍⚕️',
    Emoji('🧑‍🎓', 'student | graduate', hasSkinTone: true),
  ),
  (
    Category.SMILEYS,
    '👩‍🎓',
    Emoji(
      '🧑‍🏫',
      'teacher | instructor | lecturer | professor',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '👩‍🏫',
    Emoji('🧑‍⚖️', 'judge | justice | law | scales', hasSkinTone: true),
  ),
  (
    Category.SMILEYS,
    '👩‍⚖️',
    Emoji('🧑‍🌾', 'farmer | gardener | rancher', hasSkinTone: true),
  ),
  (Category.SMILEYS, '👩‍🌾', Emoji('🧑‍🍳', 'cook | chef', hasSkinTone: true)),
  (
    Category.SMILEYS,
    '👩‍🍳',
    Emoji(
      '🧑‍🔧',
      'mechanic | electrician | plumber | tradesperson',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '👩‍🔧',
    Emoji(
      '🧑‍🏭',
      'factory worker | assembly | factory | industrial | worker',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '👩‍🏭',
    Emoji(
      '🧑‍💼',
      'office worker | architect | business | manager | office | white-collar | worker',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '👩‍💼',
    Emoji(
      '🧑‍🔬',
      'scientist | biologist | chemist | engineer | mathematician | physicist',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '👩‍🔬',
    Emoji(
      '🧑‍💻',
      'technologist | coder | computer | developer | inventor | software',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '👩‍💻',
    Emoji(
      '🧑‍🎤',
      'singer | actor | entertainer | rock | rockstar | star',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '👩‍🎤',
    Emoji('🧑‍🎨', 'artist | palette', hasSkinTone: true),
  ),
  (
    Category.SMILEYS,
    '👩‍🎨',
    Emoji('🧑‍✈️', 'pilot | plane', hasSkinTone: true),
  ),
  (
    Category.SMILEYS,
    '👩‍✈️',
    Emoji('🧑‍🚀', 'astronaut | rocket | space', hasSkinTone: true),
  ),
  (
    Category.SMILEYS,
    '👩‍🚀',
    Emoji('🧑‍🚒', 'firefighter | fire | firetruck', hasSkinTone: true),
  ),
  (
    Category.SMILEYS,
    '👩‍🚒',
    Emoji(
      '👮',
      'police officer | apprehend | arrest | citation | cop | law | officer | over | police | pulled | undercover',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '👮‍♀️',
    Emoji('🕵️', 'detective | sleuth | spy', hasSkinTone: true),
  ),
  (
    Category.SMILEYS,
    '🕵️‍♀️',
    Emoji(
      '💂',
      'guard | buckingham | helmet | london | palace',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '💂‍♀️',
    Emoji(
      '🥷',
      'ninja | assassin | fight | fighter | hidden | person | secret | skills | sly | soldier | stealth | war',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '🥷',
    Emoji(
      '👷',
      'construction worker | build | construction | fix | hardhat | hat | man | person | rebuild | remodel | repair | work | worker',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '👷‍♀️',
    Emoji(
      '🫅',
      'person with crown | crown | monarch | noble | person | regal | royal | royalty',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '👸',
    Emoji(
      '👳',
      'person wearing turban | person | turban | wearing | person with turban',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '🤵',
    Emoji(
      '🤵‍♂️',
      'man in tuxedo | formal | groom | man | tuxedo | wedding',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '🤵‍♂️',
    Emoji(
      '🤵‍♀️',
      'woman in tuxedo | formal | tuxedo | wedding | woman',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '👰',
    Emoji('👰‍♂️', 'man with veil | man | veil | wedding', hasSkinTone: true),
  ),
  (
    Category.SMILEYS,
    '👰‍♂️',
    Emoji(
      '👰‍♀️',
      'woman with veil | bride | veil | wedding | woman | bride with veil',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '🤰',
    Emoji(
      '🫃',
      'pregnant man | belly | bloated | full | man | overeat | pregnant',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '🫃',
    Emoji(
      '🫄',
      'pregnant person | belly | bloated | full | overeat | person | pregnant | stuffed',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '🤱',
    Emoji(
      '👩‍🍼',
      'woman feeding baby | baby | feed | feeding | mom | mother | nanny | newborn | nursing | woman',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '👩‍🍼',
    Emoji(
      '👨‍🍼',
      'man feeding baby | baby | dad | father | feed | feeding | man | nanny | newborn | nursing',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '👨‍🍼',
    Emoji(
      '🧑‍🍼',
      'person feeding baby | baby | feed | feeding | nanny | newborn | nursing | parent',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '🤶',
    Emoji(
      '🧑‍🎄',
      'mx claus | christmas | mx | celebration | claus | fairy | fantasy | holiday | merry | santa | tale | xmas',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '🧑‍🎄',
    Emoji('🦸', 'superhero | good | hero | superpower', hasSkinTone: true),
  ),
  (
    Category.SMILEYS,
    '🦸‍♀️',
    Emoji(
      '🦹',
      'supervillain | bad | criminal | evil | superpower | villain',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '🦹‍♀️',
    Emoji(
      '🧙',
      'mage | fantasy | magic | play | sorcerer | sorceress | sorcery | spell | summon | witch | wizard',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '🧙‍♀️',
    Emoji(
      '🧚',
      'fairy | fairytale | fantasy | myth | person | pixie | tale | wings',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '🧚‍♀️',
    Emoji(
      '🧛',
      'vampire | dracula | blood | fangs | halloween | scary | supernatural | teeth | undead',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '🧛‍♀️',
    Emoji(
      '🧜',
      'merperson | creature | fairytale | folklore | ocean | sea | siren | trident',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '🧜‍♀️',
    Emoji(
      '🧝',
      'elf | elves | enchantment | fantasy | folklore | magic | magical | myth',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '🧝‍♀️',
    Emoji('🧞', 'genie | djinn | fantasy | jinn | lamp | myth | rub | wishes'),
  ),
  (
    Category.SMILEYS,
    '🧞‍♀️',
    Emoji(
      '🧟',
      'zombie | apocalypse | dead | halloween | horror | scary | undead | walking',
    ),
  ),
  (
    Category.SMILEYS,
    '🧌',
    Emoji(
      '💆',
      'person getting massage | face | getting | headache | massage | person | relax | relaxing | salon | soothe | spa | tension | therapy | treatment',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '💆‍♀️',
    Emoji(
      '💇',
      'person getting haircut | barber | beauty | chop | cosmetology | cut | groom | hair | haircut | parlor | person | shears | style',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '💇‍♀️',
    Emoji(
      '🚶',
      'person walking | amble | gait | hike | man | pace | pedestrian | person | stride | stroll | walk | walking',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '🚶‍♀️',
    Emoji(
      '🚶‍➡️',
      'person walking: facing right | amble | facing | gait | hike | man | pace | pedestrian | person | right | stride | stroll | walk | walking | person walking facing right | person walking right',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '🚶‍➡️',
    Emoji(
      '🚶‍♀️‍➡️',
      'woman walking: facing right | amble | facing | gait | hike | man | pace | pedestrian | right | stride | stroll | walk | walking | woman | woman walking facing right | woman walking right',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '🚶‍♀️‍➡️',
    Emoji(
      '🚶‍♂️‍➡️',
      'man walking: facing right | amble | facing | gait | hike | man | pace | pedestrian | right | stride | stroll | walk | walking | man walking facing right | man walking right',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '🚶‍♂️‍➡️',
    Emoji(
      '🧍',
      'person standing | person | stand | standing | standing person',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '🧍',
    Emoji(
      '🧍‍♂️',
      'man standing | man | stand | standing | standing man',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '🧍‍♂️',
    Emoji(
      '🧍‍♀️',
      'woman standing | stand | standing | woman | standing woman',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '🧍‍♀️',
    Emoji(
      '🧎',
      'person kneeling | kneel | kneeling | knees | person | kneeling person',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '🧎',
    Emoji(
      '🧎‍♂️',
      'man kneeling | kneel | kneeling | knees | man | kneeling man',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '🧎‍♂️',
    Emoji(
      '🧎‍♀️',
      'woman kneeling | kneel | kneeling | knees | woman | kneeling woman',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '🧎‍♀️',
    Emoji(
      '🧎‍➡️',
      'person kneeling: facing right | facing | kneel | kneeling | knees | person | right | person kneeling facing right | person kneeling right',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '🧎‍➡️',
    Emoji(
      '🧎‍♀️‍➡️',
      'woman kneeling: facing right | facing | kneel | kneeling | knees | right | woman | woman kneeling facing right | woman kneeling right',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '🧎‍♀️‍➡️',
    Emoji(
      '🧎‍♂️‍➡️',
      'man kneeling: facing right | facing | kneel | kneeling | knees | man | right | man kneeling facing right | man kneeling right',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '🧎‍♂️‍➡️',
    Emoji(
      '🧑‍🦯',
      'person with white cane | accessibility | blind | cane | person | probing | white | person with probing cane',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '🧑‍🦯',
    Emoji(
      '🧑‍🦯‍➡️',
      'person with white cane: facing right | accessibility | blind | cane | facing | person | probing | right | white | person with white cane facing right | person with white cane right',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '🧑‍🦯‍➡️',
    Emoji(
      '👨‍🦯',
      'man with white cane | accessibility | blind | cane | man | probing | white | man with probing cane',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '👨‍🦯',
    Emoji(
      '👨‍🦯‍➡️',
      'man with white cane: facing right | accessibility | blind | cane | facing | man | probing | right | white | man with white cane facing right | man with white cane right',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '👨‍🦯‍➡️',
    Emoji(
      '👩‍🦯',
      'woman with white cane | accessibility | blind | cane | probing | white | woman | woman with probing cane',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '👩‍🦯',
    Emoji(
      '👩‍🦯‍➡️',
      'woman with white cane: facing right | accessibility | blind | cane | facing | probing | right | white | woman | woman with white cane facing right | woman with white cane right',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '👩‍🦯‍➡️',
    Emoji(
      '🧑‍🦼',
      'person in motorized wheelchair | accessibility | motorized | person | wheelchair',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '🧑‍🦼',
    Emoji(
      '🧑‍🦼‍➡️',
      'person in motorized wheelchair: facing right | accessibility | facing | motorized | person | right | wheelchair | person in motorized wheelchair facing right | person in motorized wheelchair right',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '🧑‍🦼‍➡️',
    Emoji(
      '👨‍🦼',
      'man in motorized wheelchair | accessibility | man | motorized | wheelchair',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '👨‍🦼',
    Emoji(
      '👨‍🦼‍➡️',
      'man in motorized wheelchair: facing right | accessibility | facing | man | motorized | right | wheelchair | man in motorized wheelchair facing right | man in motorized wheelchair right',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '👨‍🦼‍➡️',
    Emoji(
      '👩‍🦼',
      'woman in motorized wheelchair | accessibility | motorized | wheelchair | woman',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '👩‍🦼',
    Emoji(
      '👩‍🦼‍➡️',
      'woman in motorized wheelchair: facing right | accessibility | facing | motorized | right | wheelchair | woman | woman in motorized wheelchair facing right | woman in motorized wheelchair right',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '👩‍🦼‍➡️',
    Emoji(
      '🧑‍🦽',
      'person in manual wheelchair | accessibility | manual | person | wheelchair',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '🧑‍🦽',
    Emoji(
      '🧑‍🦽‍➡️',
      'person in manual wheelchair: facing right | accessibility | facing | manual | person | right | wheelchair | person in manual wheelchair facing right | person in manual wheelchair right',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '🧑‍🦽‍➡️',
    Emoji(
      '👨‍🦽',
      'man in manual wheelchair | accessibility | man | manual | wheelchair',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '👨‍🦽',
    Emoji(
      '👨‍🦽‍➡️',
      'man in manual wheelchair: facing right | accessibility | facing | man | manual | right | wheelchair | man in manual wheelchair facing right | man in manual wheelchair right',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '👨‍🦽‍➡️',
    Emoji(
      '👩‍🦽',
      'woman in manual wheelchair | accessibility | manual | wheelchair | woman',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '👩‍🦽',
    Emoji(
      '👩‍🦽‍➡️',
      'woman in manual wheelchair: facing right | accessibility | facing | manual | right | wheelchair | woman | woman in manual wheelchair facing right | woman in manual wheelchair right',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '👩‍🦽‍➡️',
    Emoji(
      '🏃',
      'person running | fast | hurry | marathon | move | person | quick | race | racing | run | rush | speed | runner | running',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '🏃‍♀️',
    Emoji(
      '🏃‍➡️',
      'person running: facing right | facing | fast | hurry | marathon | move | person | quick | race | racing | right | run | rush | speed | person running facing right | person running right',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '🏃‍➡️',
    Emoji(
      '🏃‍♀️‍➡️',
      'woman running: facing right | facing | fast | hurry | marathon | move | quick | race | racing | right | run | rush | speed | woman | woman running facing right | woman running right',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '🏃‍♀️‍➡️',
    Emoji(
      '🏃‍♂️‍➡️',
      'man running: facing right | facing | fast | hurry | man | marathon | move | quick | race | racing | right | run | rush | speed | man running facing right | man running right',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '🕴️',
    Emoji(
      '👯',
      'people with bunny ears | bestie | bff | bunny | counterpart | dancer | double | ear | identical | pair | party | partying | people | soulmate | twin | twinsies | dancers | people with bunny ears partying',
    ),
  ),
  (
    Category.SMILEYS,
    '👯‍♀️',
    Emoji(
      '🧖',
      'person in steamy room | day | luxurious | pamper | person | relax | room | sauna | spa | steam | steambath | unwind | sauna person',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '🧖‍♀️',
    Emoji(
      '🧗',
      'person climbing | climb | climber | climbing | mountain | person | rock | scale | up',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '🧗‍♀️',
    Emoji('🤺', 'person fencing | fencer | fencing | person | sword'),
  ),
  (
    Category.SMILEYS,
    '🏂',
    Emoji(
      '🏌️',
      'person golfing | ball | birdie | caddy | driving | golf | golfing | green | person | pga | putt | range | tee | golfer',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '🏌️‍♀️',
    Emoji(
      '🏄',
      'person surfing | beach | ocean | person | sport | surf | surfer | surfing | swell | waves',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '🏄‍♀️',
    Emoji(
      '🚣',
      'person rowing boat | boat | canoe | cruise | fishing | lake | oar | paddle | person | raft | river | row | rowboat | rowing',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '🚣‍♀️',
    Emoji(
      '🏊',
      'person swimming | freestyle | person | sport | swim | swimmer | swimming | triathlon',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '🏊‍♀️',
    Emoji(
      '⛹️',
      'person bouncing ball | athletic | ball | basketball | bouncing | championship | dribble | net | person | player | throw | bouncing ball person',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '⛹️‍♀️',
    Emoji(
      '🏋️',
      'person lifting weights | barbell | bodybuilder | deadlift | lifter | lifting | person | powerlifting | weight | weightlifter | weights | workout | weight lifting | weight lifter',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '🏋️‍♀️',
    Emoji(
      '🚴',
      'person biking | bicycle | bicyclist | bike | biking | cycle | cyclist | person | riding | sport',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '🚴‍♀️',
    Emoji(
      '🚵',
      'person mountain biking | bicycle | bicyclist | bike | biking | cycle | cyclist | mountain | person | riding | sport | mountain bicyclist | mountain biking',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '🚵‍♀️',
    Emoji(
      '🤸',
      'person cartwheeling | active | cartwheel | cartwheeling | excited | flip | gymnastics | happy | person | somersault | person cartwheel',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '🤸‍♀️',
    Emoji(
      '🤼',
      'people wrestling | combat | duel | grapple | people | ring | tournament | wrestle | wrestling | wrestlers',
    ),
  ),
  (
    Category.SMILEYS,
    '🤼‍♀️',
    Emoji(
      '🤽',
      'person playing water polo | person | playing | polo | sport | swimming | water | waterpolo | water polo',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '🤽‍♀️',
    Emoji(
      '🤾',
      'person playing handball | athletics | ball | catch | chuck | handball | hurl | lob | person | pitch | playing | sport | throw | toss | handball person',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '🤾‍♀️',
    Emoji(
      '🤹',
      'person juggling | act | balance | balancing | handle | juggle | juggling | manage | multitask | person | skill | juggling person | juggler',
      hasSkinTone: true,
    ),
  ),
  (
    Category.SMILEYS,
    '🛌',
    Emoji(
      '🧑‍🤝‍🧑',
      'people holding hands | bae | bestie | bff | couple | dating | flirt | friends | hand | hold | people | twins',
    ),
  ),
  (
    Category.SMILEYS,
    '💏',
    Emoji(
      '👩‍❤️‍💋‍👨',
      'kiss: woman, man | anniversary | babe | bae | couple | date | dating | heart | kiss | love | man | mwah | person | romance | together | woman | xoxo | kiss woman man | couplekiss man woman | kiss mw | kiss wm',
    ),
  ),
  (
    Category.SMILEYS,
    '💑',
    Emoji(
      '👩‍❤️‍👨',
      'couple with heart: woman, man | anniversary | babe | bae | couple | dating | heart | kiss | love | man | person | relationship | romance | together | woman | you | couple with heart woman man | couple with heart mw | couple with heart wm',
    ),
  ),
  (
    Category.SMILEYS,
    '👪',
    Emoji(
      '🧑‍🧑‍🧒',
      'family: adult, adult, child | adult | child | family | family adult adult child | family aac',
    ),
  ),
  (
    Category.SMILEYS,
    '🧑‍🧑‍🧒',
    Emoji(
      '🧑‍🧑‍🧒‍🧒',
      'family: adult, adult, child, child | adult | child | family | family adult adult child child | family aacc',
    ),
  ),
  (
    Category.SMILEYS,
    '🧑‍🧑‍🧒‍🧒',
    Emoji(
      '🧑‍🧒',
      'family: adult, child | adult | child | family | family adult child | family aa | family ac',
    ),
  ),
  (
    Category.SMILEYS,
    '🧑‍🧒',
    Emoji(
      '🧑‍🧒‍🧒',
      'family: adult, child, child | adult | child | family | family adult child child | family acc',
    ),
  ),
  (
    Category.SMILEYS,
    '👣',
    Emoji(
      '🫆',
      'fingerprint | clue | crime | detective | forensics | identity | mystery | print | safety | trace',
    ),
  ),
  (Category.ANIMALS, '🦍', Emoji('🦧', 'orangutan | animal | ape | monkey')),
  (
    Category.ANIMALS,
    '🐕',
    Emoji('🦮', 'guide dog | accessibility | animal | blind | dog | guide'),
  ),
  (
    Category.ANIMALS,
    '🦮',
    Emoji(
      '🐕‍🦺',
      'service dog | accessibility | animal | assistance | dog | service',
    ),
  ),
  (
    Category.ANIMALS,
    '🐈',
    Emoji(
      '🐈‍⬛',
      'black cat | animal | black | cat | feline | halloween | meow | unlucky',
    ),
  ),
  (
    Category.ANIMALS,
    '🐴',
    Emoji('🫎', 'moose | alces | animal | antlers | elk | mammal'),
  ),
  (
    Category.ANIMALS,
    '🫎',
    Emoji(
      '🫏',
      'donkey | animal | ass | burro | hinny | mammal | mule | stubborn',
    ),
  ),
  (Category.ANIMALS, '🦓', Emoji('🦌', 'deer | animal')),
  (
    Category.ANIMALS,
    '🦌',
    Emoji('🦬', 'bison | animal | buffalo | herd | wisent'),
  ),
  (
    Category.ANIMALS,
    '🐘',
    Emoji('🦣', 'mammoth | animal | extinction | large | tusk | wooly'),
  ),
  (Category.ANIMALS, '🐿️', Emoji('🦫', 'beaver | animal | dam | teeth')),
  (
    Category.ANIMALS,
    '🐻',
    Emoji(
      '🐻‍❄️',
      'polar bear | animal | arctic | bear | polar | white | polar bear face',
    ),
  ),
  (Category.ANIMALS, '🐼', Emoji('🦥', 'sloth | lazy | slow')),
  (Category.ANIMALS, '🦥', Emoji('🦦', 'otter | animal | fishing | playful')),
  (Category.ANIMALS, '🦦', Emoji('🦨', 'skunk | animal | stink')),
  (
    Category.ANIMALS,
    '🦉',
    Emoji('🦤', 'dodo | animal | bird | extinction | large | ornithology'),
  ),
  (
    Category.ANIMALS,
    '🦤',
    Emoji('🪶', 'feather | bird | flight | light | plumage'),
  ),
  (
    Category.ANIMALS,
    '🪶',
    Emoji(
      '🦩',
      'flamingo | animal | bird | flamboyant | ornithology | tropical',
    ),
  ),
  (
    Category.ANIMALS,
    '🦜',
    Emoji(
      '🪽',
      'wing | angelic | ascend | aviation | bird | fly | flying | heavenly | mythology | soar',
    ),
  ),
  (
    Category.ANIMALS,
    '🪽',
    Emoji(
      '🐦‍⬛',
      'black bird | animal | beak | bird | black | caw | corvid | crow | ornithology | raven | rook',
    ),
  ),
  (
    Category.ANIMALS,
    '🐦‍⬛',
    Emoji(
      '🪿',
      'goose | animal | bird | duck | flock | fowl | gaggle | gander | geese | honk | ornithology | silly',
    ),
  ),
  (
    Category.ANIMALS,
    '🪿',
    Emoji(
      '🐦‍🔥',
      'phoenix | ascend | ascension | emerge | fantasy | firebird | glory | immortal | rebirth | reincarnation | reinvent | renewal | revival | revive | rise | transform',
    ),
  ),
  (Category.ANIMALS, '🐬', Emoji('🦭', 'seal | animal | lion | ocean | sea')),
  (
    Category.ANIMALS,
    '🪸',
    Emoji(
      '🪼',
      'jellyfish | animal | aquarium | burn | invertebrate | jelly | life | marine | ocean | ouch | plankton | sea | sting | stinger | tentacles',
    ),
  ),
  (Category.ANIMALS, '🦑', Emoji('🦪', 'oyster | diving | pearl')),
  (Category.ANIMALS, '🐝', Emoji('🪲', 'beetle | animal | bug | insect')),
  (
    Category.ANIMALS,
    '🦗',
    Emoji('🪳', 'cockroach | animal | insect | pest | roach'),
  ),
  (
    Category.ANIMALS,
    '🦟',
    Emoji('🪰', 'fly | animal | disease | insect | maggot | pest | rotting'),
  ),
  (
    Category.ANIMALS,
    '🪰',
    Emoji('🪱', 'worm | animal | annelid | earthworm | parasite'),
  ),
  (
    Category.ANIMALS,
    '🌷',
    Emoji(
      '🪻',
      'hyacinth | bloom | bluebonnet | flower | indigo | lavender | lilac | lupine | plant | purple | shrub | snapdragon | spring | violet',
    ),
  ),
  (
    Category.ANIMALS,
    '🌱',
    Emoji(
      '🪴',
      'potted plant | decor | grow | house | nurturing | plant | pot | potted',
    ),
  ),
  (
    Category.ANIMALS,
    '🍄',
    Emoji(
      '🪾',
      'leafless tree | bare | barren | branches | dead | drought | leafless | tree | trunk | winter | wood',
    ),
  ),
  (
    Category.FOODS,
    '🍋',
    Emoji(
      '🍋‍🟩',
      'lime | acidity | citrus | cocktail | fruit | garnish | key | margarita | mojito | refreshing | salsa | sour | tangy | tequila | tropical | zest',
    ),
  ),
  (
    Category.FOODS,
    '🍓',
    Emoji(
      '🫐',
      'blueberries | berries | berry | bilberry | blue | blueberry | food | fruit',
    ),
  ),
  (Category.FOODS, '🍅', Emoji('🫒', 'olive | food')),
  (
    Category.FOODS,
    '🌶️',
    Emoji('🫑', 'bell pepper | bell | capsicum | food | pepper | vegetable'),
  ),
  (Category.FOODS, '🥦', Emoji('🧄', 'garlic | flavoring')),
  (Category.FOODS, '🧄', Emoji('🧅', 'onion | flavoring')),
  (
    Category.FOODS,
    '🌰',
    Emoji(
      '🫚',
      'ginger root | beer | ginger | health | herb | natural | root | spice',
    ),
  ),
  (
    Category.FOODS,
    '🫚',
    Emoji(
      '🫛',
      'pea pod | beans | beanstalk | edamame | legume | pea | pod | soybean | vegetable | veggie',
    ),
  ),
  (
    Category.FOODS,
    '🫛',
    Emoji(
      '🍄‍🟫',
      'brown mushroom | food | fungi | fungus | mushroom | nature | pizza | portobello | shiitake | shroom | spore | sprout | toppings | truffle | vegetable | vegetarian | veggie',
    ),
  ),
  (
    Category.FOODS,
    '🍄‍🟫',
    Emoji(
      '🫜',
      'root vegetable | beet | food | garden | radish | root | salad | turnip | vegetable | vegetarian',
    ),
  ),
  (
    Category.FOODS,
    '🥖',
    Emoji(
      '🫓',
      'flatbread | arepa | bread | food | gordita | lavash | naan | pita',
    ),
  ),
  (Category.FOODS, '🥞', Emoji('🧇', 'waffle | breakfast | indecisive | iron')),
  (
    Category.FOODS,
    '🌯',
    Emoji('🫔', 'tamale | food | mexican | pamonha | wrapped'),
  ),
  (Category.FOODS, '🥙', Emoji('🧆', 'falafel | chickpea | meatball')),
  (Category.FOODS, '🧆', Emoji('🥚', 'egg | breakfast | food')),
  (
    Category.FOODS,
    '🍲',
    Emoji('🫕', 'fondue | cheese | chocolate | food | melted | pot | ski'),
  ),
  (Category.FOODS, '🍿', Emoji('🧈', 'butter | dairy')),
  (
    Category.FOODS,
    '☕',
    Emoji('🫖', 'teapot | brew | drink | food | pot | tea'),
  ),
  (
    Category.FOODS,
    '🥤',
    Emoji(
      '🧋',
      'bubble tea | boba | bubble | food | milk | pearl | tea | boba drink',
    ),
  ),
  (
    Category.FOODS,
    '🧋',
    Emoji(
      '🧃',
      'beverage box | beverage | box | juice | straw | sweet | juice box',
    ),
  ),
  (Category.FOODS, '🧉', Emoji('🧊', 'ice | cold | cube | iceberg | ice cube')),
  (
    Category.TRAVEL,
    '🧱',
    Emoji('🪨', 'rock | boulder | heavy | solid | stone | tough'),
  ),
  (Category.TRAVEL, '🪨', Emoji('🪵', 'wood | log | lumber | timber')),
  (
    Category.TRAVEL,
    '🪵',
    Emoji('🛖', 'hut | home | house | roundhouse | shelter | yurt'),
  ),
  (Category.TRAVEL, '🕌', Emoji('🛕', 'hindu temple | hindu | temple')),
  (
    Category.TRAVEL,
    '🚘',
    Emoji(
      '🚙',
      'sport utility vehicle | car | drive | recreational | sport | sportutility | utility | vehicle | blue car | suv',
    ),
  ),
  (
    Category.TRAVEL,
    '🚙',
    Emoji(
      '🛻',
      'pickup truck | automobile | car | flatbed | pick-up | pickup | transportation | truck',
    ),
  ),
  (
    Category.TRAVEL,
    '🛵',
    Emoji('🦽', 'manual wheelchair | accessibility | manual | wheelchair'),
  ),
  (
    Category.TRAVEL,
    '🦽',
    Emoji(
      '🦼',
      'motorized wheelchair | accessibility | motorized | wheelchair',
    ),
  ),
  (Category.TRAVEL, '🦼', Emoji('🛺', 'auto rickshaw | auto | rickshaw | tuk')),
  (Category.TRAVEL, '🚏', Emoji('🛣️', 'motorway | highway | road')),
  (Category.TRAVEL, '⛵', Emoji('🛶', 'canoe | boat')),
  (
    Category.TRAVEL,
    '🛬',
    Emoji('🪂', 'parachute | hang-glide | parasail | skydive'),
  ),
  (
    Category.TRAVEL,
    '🌞',
    Emoji('🪐', 'ringed planet | planet | ringed | saturn | saturnine'),
  ),
  (
    Category.ACTIVITIES,
    '🎣',
    Emoji('🤿', 'diving mask | diving | mask | scuba | snorkeling'),
  ),
  (Category.ACTIVITIES, '🎯', Emoji('🪀', 'yo-yo | fluctuate | toy | yo yo')),
  (
    Category.ACTIVITIES,
    '🔮',
    Emoji('🪄', 'magic wand | magic | magician | wand | witch | wizard'),
  ),
  (
    Category.ACTIVITIES,
    '🧸',
    Emoji(
      '🪅',
      'piñata | candy | celebrate | celebration | cinco | de | festive | mayo | party | pinada | pinata',
    ),
  ),
  (
    Category.ACTIVITIES,
    '🪩',
    Emoji(
      '🪆',
      'nesting dolls | babooshka | baboushka | babushka | doll | dolls | matryoshka | nesting | russia',
    ),
  ),
  (
    Category.ACTIVITIES,
    '🧵',
    Emoji(
      '🪡',
      'sewing needle | embroidery | needle | sew | sewing | stitches | sutures | tailoring | thread',
    ),
  ),
  (
    Category.ACTIVITIES,
    '🧶',
    Emoji('🪢', 'knot | cord | rope | tangled | tie | twine | twist'),
  ),
  (
    Category.OBJECTS,
    '🥼',
    Emoji('🦺', 'safety vest | emergency | safety | vest'),
  ),
  (Category.OBJECTS, '👘', Emoji('🥻', 'sari | clothing | dress')),
  (
    Category.OBJECTS,
    '🥻',
    Emoji(
      '🩱',
      'one-piece swimsuit | bathing | one-piece | suit | swimsuit | one piece swimsuit',
    ),
  ),
  (
    Category.OBJECTS,
    '🩱',
    Emoji(
      '🩲',
      'briefs | bathing | one-piece | suit | swimsuit | underwear | swim brief',
    ),
  ),
  (
    Category.OBJECTS,
    '🩲',
    Emoji('🩳', 'shorts | bathing | pants | suit | swimsuit | underwear'),
  ),
  (
    Category.OBJECTS,
    '👚',
    Emoji(
      '🪭',
      'folding hand fan | clack | clap | cool | cooling | dance | fan | flirt | flutter | folding | hand | hot | shy | folding fan',
    ),
  ),
  (
    Category.OBJECTS,
    '🎒',
    Emoji(
      '🩴',
      'thong sandal | beach | flip | flop | sandal | sandals | shoe | thong | thongs | zōri',
    ),
  ),
  (
    Category.OBJECTS,
    '👡',
    Emoji('🩰', 'ballet shoes | ballet | dance | shoes'),
  ),
  (
    Category.OBJECTS,
    '👢',
    Emoji('🪮', 'hair pick | afro | comb | groom | hair | pick'),
  ),
  (
    Category.OBJECTS,
    '🧢',
    Emoji(
      '🪖',
      'military helmet | army | helmet | military | soldier | war | warrior',
    ),
  ),
  (
    Category.OBJECTS,
    '🎺',
    Emoji(
      '🪗',
      'accordion | box | concertina | instrument | music | squeeze | squeezebox',
    ),
  ),
  (Category.OBJECTS, '🎻', Emoji('🪕', 'banjo | music | stringed')),
  (
    Category.OBJECTS,
    '🥁',
    Emoji('🪘', 'long drum | beat | conga | drum | instrument | long | rhythm'),
  ),
  (
    Category.OBJECTS,
    '🪘',
    Emoji(
      '🪇',
      'maracas | cha | dance | instrument | music | party | percussion | rattle | shake | shaker',
    ),
  ),
  (
    Category.OBJECTS,
    '🪇',
    Emoji(
      '🪈',
      'flute | band | fife | flautist | instrument | marching | music | orchestra | piccolo | pipe | recorder | woodwind',
    ),
  ),
  (
    Category.OBJECTS,
    '🪈',
    Emoji('🪉', 'harp | cupid | instrument | love | music | orchestra'),
  ),
  (
    Category.OBJECTS,
    '🏮',
    Emoji('🪔', 'diya lamp | diya | lamp | light | oil'),
  ),
  (Category.OBJECTS, '📓', Emoji('📒', 'ledger | notebook')),
  (
    Category.OBJECTS,
    '🏷️',
    Emoji(
      '🪙',
      'coin | dollar | euro | gold | metal | money | rich | silver | treasure',
    ),
  ),
  (
    Category.OBJECTS,
    '🧾',
    Emoji(
      '💹',
      'chart increasing with yen | bank | chart | currency | graph | growth | increasing | market | money | rise | trend | upward | yen',
    ),
  ),
  (
    Category.OBJECTS,
    '🔨',
    Emoji('🪓', 'axe | ax | chop | hatchet | split | wood'),
  ),
  (
    Category.OBJECTS,
    '🛡️',
    Emoji(
      '🪚',
      'carpentry saw | carpenter | carpentry | cut | lumber | saw | tool | trim',
    ),
  ),
  (
    Category.OBJECTS,
    '🔧',
    Emoji('🪛', 'screwdriver | flathead | handy | screw | tool'),
  ),
  (
    Category.OBJECTS,
    '⚖️',
    Emoji(
      '🦯',
      'white cane | accessibility | blind | cane | probing | white | probing cane',
    ),
  ),
  (
    Category.OBJECTS,
    '🔗',
    Emoji(
      '⛓️‍💥',
      'broken chain | break | breaking | broken | chain | cuffs | freedom',
    ),
  ),
  (
    Category.OBJECTS,
    '⛓️',
    Emoji('🪝', 'hook | catch | crook | curve | ensnare | point | selling'),
  ),
  (Category.OBJECTS, '🧲', Emoji('🪜', 'ladder | climb | rung | step')),
  (
    Category.OBJECTS,
    '🪜',
    Emoji(
      '🪏',
      'shovel | bury | dig | garden | hole | plant | scoop | snow | spade',
    ),
  ),
  (
    Category.OBJECTS,
    '💉',
    Emoji(
      '🩸',
      'drop of blood | bleed | blood | donation | drop | injury | medicine | menstruation',
    ),
  ),
  (
    Category.OBJECTS,
    '💊',
    Emoji('🩹', 'adhesive bandage | adhesive | bandage | bandaid'),
  ),
  (
    Category.OBJECTS,
    '🩼',
    Emoji('🩺', 'stethoscope | doctor | heart | medicine'),
  ),
  (
    Category.OBJECTS,
    '🚪',
    Emoji('🛗', 'elevator | accessibility | hoist | lift'),
  ),
  (
    Category.OBJECTS,
    '🛗',
    Emoji('🪞', 'mirror | makeup | reflection | reflector | speculum'),
  ),
  (
    Category.OBJECTS,
    '🪞',
    Emoji('🪟', 'window | air | frame | fresh | opening | transparent | view'),
  ),
  (Category.OBJECTS, '🛋️', Emoji('🪑', 'chair | seat | sit')),
  (
    Category.OBJECTS,
    '🚽',
    Emoji('🪠', 'plunger | cup | force | plumber | poop | suction | toilet'),
  ),
  (
    Category.OBJECTS,
    '🛁',
    Emoji(
      '🪤',
      'mouse trap | bait | cheese | lure | mouse | mousetrap | snare | trap',
    ),
  ),
  (Category.OBJECTS, '🪤', Emoji('🪒', 'razor | sharp | shave')),
  (Category.OBJECTS, '🧻', Emoji('🪣', 'bucket | cask | pail | vat')),
  (
    Category.OBJECTS,
    '🫧',
    Emoji(
      '🪥',
      'toothbrush | bathroom | brush | clean | dental | hygiene | teeth | toiletry',
    ),
  ),
  (
    Category.OBJECTS,
    '🧯',
    Emoji('🛒', 'shopping cart | cart | shopping | trolley'),
  ),
  (
    Category.OBJECTS,
    '⚰️',
    Emoji(
      '🪦',
      'headstone | cemetery | dead | grave | graveyard | memorial | rip | tomb | tombstone',
    ),
  ),
  (
    Category.OBJECTS,
    '🗿',
    Emoji(
      '🪧',
      'placard | card | demonstration | notice | picket | plaque | protest | sign',
    ),
  ),
  (
    Category.SYMBOLS,
    '🚷',
    Emoji(
      '📵',
      'no mobile phones | cell | forbidden | mobile | no | not | phone | phones | prohibited | telephone',
    ),
  ),
  (
    Category.SYMBOLS,
    '🔯',
    Emoji(
      '🪯',
      'khanda | deg | fateh | khalsa | sikh | sikhism | tegh | religion',
    ),
  ),
  (
    Category.SYMBOLS,
    '⏩',
    Emoji(
      '⏭️',
      'next track button | arrow | button | next | scene | track | triangle | next track',
    ),
  ),
  (
    Category.SYMBOLS,
    '⏭️',
    Emoji(
      '⏯️',
      'play or pause button | arrow | button | pause | play | right | triangle | play pause',
    ),
  ),
  (
    Category.SYMBOLS,
    '⏪',
    Emoji(
      '⏮️',
      'last track button | arrow | button | last | previous | scene | track | triangle | previous track button | previous track',
    ),
  ),
  (
    Category.SYMBOLS,
    '⏬',
    Emoji('⏸️', 'pause button | bar | button | double | pause | vertical'),
  ),
  (
    Category.SYMBOLS,
    '⏹️',
    Emoji('⏺️', 'record button | button | circle | record'),
  ),
  (
    Category.SYMBOLS,
    '📶',
    Emoji(
      '🛜',
      'wireless | broadband | computer | connectivity | hotspot | internet | network | router | smartphone | wi-fi | wifi | wlan',
    ),
  ),
  (Category.SYMBOLS, '📴', Emoji('♀️', 'female sign | female | sign | woman')),
  (Category.SYMBOLS, '♀️', Emoji('♂️', 'male sign | male | man | sign')),
  (
    Category.SYMBOLS,
    '♂️',
    Emoji('⚧️', 'transgender symbol | symbol | transgender'),
  ),
  (Category.SYMBOLS, '❗', Emoji('〰️', 'wavy dash | dash | punctuation | wavy')),
  (
    Category.SYMBOLS,
    '〰️',
    Emoji('💱', 'currency exchange | bank | currency | exchange | money'),
  ),
  (
    Category.SYMBOLS,
    '💱',
    Emoji(
      '💲',
      'heavy dollar sign | billion | cash | charge | currency | dollar | heavy | million | money | pay | sign',
    ),
  ),
  (
    Category.SYMBOLS,
    '💲',
    Emoji(
      '⚕️',
      'medical symbol | aesculapius | medical | medicine | staff | symbol',
    ),
  ),
  (
    Category.SYMBOLS,
    '♻️',
    Emoji('⚜️', 'fleur-de-lis | knights | fleur de lis'),
  ),
  (
    Category.SYMBOLS,
    '™️',
    Emoji(
      '🫟',
      'splatter | drip | holi | ink | liquid | mess | paint | spill | stain',
    ),
  ),
  (
    Category.SYMBOLS,
    '#️⃣',
    Emoji('*️⃣', 'keycap: * | keycap | keycap asterisk | asterisk'),
  ),
  (Category.SYMBOLS, '🔴', Emoji('🟠', 'orange circle | circle | orange')),
  (Category.SYMBOLS, '🟠', Emoji('🟡', 'yellow circle | circle | yellow')),
  (Category.SYMBOLS, '🟡', Emoji('🟢', 'green circle | circle | green')),
  (Category.SYMBOLS, '🔵', Emoji('🟣', 'purple circle | circle | purple')),
  (Category.SYMBOLS, '🟣', Emoji('🟤', 'brown circle | brown | circle')),
  (
    Category.SYMBOLS,
    '⚪',
    Emoji('🟥', 'red square | card | penalty | red | square'),
  ),
  (Category.SYMBOLS, '🟥', Emoji('🟧', 'orange square | orange | square')),
  (
    Category.SYMBOLS,
    '🟧',
    Emoji('🟨', 'yellow square | card | penalty | square | yellow'),
  ),
  (Category.SYMBOLS, '🟨', Emoji('🟩', 'green square | green | square')),
  (Category.SYMBOLS, '🟩', Emoji('🟦', 'blue square | blue | square')),
  (Category.SYMBOLS, '🟦', Emoji('🟪', 'purple square | purple | square')),
  (Category.SYMBOLS, '🟪', Emoji('🟫', 'brown square | brown | square')),
  (
    Category.SYMBOLS,
    '💠',
    Emoji('🔘', 'radio button | button | geometric | radio'),
  ),
  (
    Category.FLAGS,
    '🇨🇵',
    Emoji('🇨🇶', 'flag: sark | cq | flag | flag sark | flag cq | sark'),
  ),
  (
    Category.FLAGS,
    '🇿🇼',
    Emoji(
      '🏴󠁧󠁢󠁥󠁮󠁧󠁿',
      'flag: england | flag | gbeng | flag england | england | flag gbeng',
    ),
  ),
  (
    Category.FLAGS,
    '🏴󠁧󠁢󠁥󠁮󠁧󠁿',
    Emoji(
      '🏴󠁧󠁢󠁳󠁣󠁴󠁿',
      'flag: scotland | flag | gbsct | flag scotland | scotland | flag gbsct',
    ),
  ),
  (
    Category.FLAGS,
    '🏴󠁧󠁢󠁳󠁣󠁴󠁿',
    Emoji(
      '🏴󠁧󠁢󠁷󠁬󠁳󠁿',
      'flag: wales | flag | gbwls | flag wales | wales | flag gbwls',
    ),
  ),
];
