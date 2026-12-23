<template>
  <div data-test="system-map">
    <!-- a computer: the picture -->
    <svg v-if="!compact" class="map" :viewBox="`0 0 1000 ${wideH}`" role="group" aria-label="A map of your NAS: its boot flashes, disks, backups and media library, your apps, and the off-site cloud" data-test="map-svg">
      <defs><marker id="arr" viewBox="0 0 10 10" refX="8" refY="5" markerWidth="11" markerHeight="11" markerUnits="userSpaceOnUse" orient="auto-start-reverse"><path d="M0 0L10 5L0 10z" fill="currentColor" /></marker></defs>

      <!-- apps -->
      <g class="zone"><rect x="14" y="40" width="230" height="490" rx="14" /><text x="30" y="68" class="zt">Apps ({{ apps.length }})</text></g>
      <g v-for="(a, i) in shownApps" :key="a.name" class="item" role="button" tabindex="0" :aria-label="a.name + (a.update.available ? ', update available' : '')" :data-test="'map-app-' + a.name" @click="$emit('app', a.name)" @keydown.enter="$emit('app', a.name)" @keydown.space.prevent="$emit('app', a.name)">
        <rect :x="28" :y="82 + i * 36" width="202" height="30" rx="8" /><text :x="42" :y="102 + i * 36" class="t">{{ a.name }}</text>
        <template v-if="a.update.available"><circle :cx="212" :cy="97 + i * 36" r="7" class="bd-note" /><text :x="212" :y="101 + i * 36" class="g">↑</text></template>
        <template v-else-if="a.attention"><circle :cx="212" :cy="97 + i * 36" r="7" class="bd-warn" /><text :x="212" :y="101 + i * 36" class="g">!</text></template>
      </g>
      <g v-if="apps.length > shownApps.length" class="item" role="button" tabindex="0" data-test="map-apps-more" @click="$emit('go', { tab: 'apps' })" @keydown.enter="$emit('go', { tab: 'apps' })" @keydown.space.prevent="$emit('go', { tab: 'apps' })"><rect x="28" :y="82 + shownApps.length * 36" width="202" height="30" rx="8" /><text x="42" :y="102 + shownApps.length * 36" class="t sub">+ {{ apps.length - shownApps.length }} more</text></g>

      <!-- the NAS -->
      <g class="zone"><rect x="268" y="14" width="482" :height="wideH - 28" rx="16" /><text x="318" y="40" class="zt">Your NAS</text><path :d="G.nas" transform="translate(286 20) scale(1.1)" class="glyph" /></g>
      <rect x="288" y="56" width="360" height="140" rx="14" class="chassis" />
      <g v-for="i in 4" :key="i"><rect :x="302 + (i - 1) * 82" y="70" width="72" height="96" rx="6" class="bay" /><rect :x="302 + (i - 1) * 82 + 20" y="152" width="32" height="6" rx="3" class="handle" /><circle :cx="302 + (i - 1) * 82 + 11" cy="81" r="3" class="led" /></g>
      <path d="M302 182 H520" class="vent" /><path d="M302 187 H520" class="vent" /><circle cx="624" cy="180" r="9" class="pwr" /><path :d="G.power" transform="translate(616 172) scale(0.67)" class="pwrg" />

      <!-- the boot flashes: real-looking sticks, plugged into the side -->
      <g class="item stick" role="button" tabindex="0" aria-label="Main boot flash" data-test="map-flash-main" @click="open('spare')" @keydown.enter="open('spare')" @keydown.space.prevent="open('spare')"><rect x="648" y="80" width="18" height="12" class="conn" /><rect x="654" y="83" width="4" height="2" class="pin" /><rect x="654" y="87" width="4" height="2" class="pin" /><rect x="666" y="74" width="62" height="24" rx="6" class="sbody" /><circle cx="718" cy="86" r="2.6" class="hole" /><text x="692" y="90" class="t s c wh">MOS</text></g>
      <g v-if="spare.use" class="item stick" role="button" tabindex="0" aria-label="Spare boot flash" data-test="map-flash-spare" @click="open('spare')" @keydown.enter="open('spare')" @keydown.space.prevent="open('spare')"><rect x="648" y="124" width="18" height="12" class="conn" /><rect x="654" y="127" width="4" height="2" class="pin" /><rect x="654" y="131" width="4" height="2" class="pin" /><rect x="666" y="118" width="62" height="24" rx="6" class="sbody" /><circle cx="718" cy="130" r="2.6" class="hole" /><text x="692" y="134" class="t s c wh">SPARE</text><circle cx="728" cy="118" r="8" :class="'bd-' + (spare.badge || 'ok')" /><text x="728" y="122" class="g">{{ GLYPH[spare.badge || 'ok'] }}</text></g>
      <g v-else class="item stick off" data-test="map-flash-spare-off"><rect x="648" y="124" width="18" height="12" class="conn" /><rect x="666" y="118" width="62" height="24" rx="6" class="sbody" /><text x="697" y="134" class="t s c">no spare</text></g>
      <path v-if="spare.use" d="M697 98 V116" class="line sync" marker-end="url(#arr)" />
      <g v-if="boot.use" class="item" role="button" tabindex="0" aria-label="Weekly boot test" data-test="map-boot" @click="open('boot')" @keydown.enter="open('boot')" @keydown.space.prevent="open('boot')"><rect x="520" y="204" width="128" height="20" rx="6" /><text x="530" y="218" class="t s">Boot test</text><circle cx="634" cy="214" r="7" :class="'bd-' + (boot.badge || 'wait')" /><text x="634" y="218" class="g">{{ GLYPH[boot.badge || 'wait'] }}</text></g>
      <g v-else class="item off" data-test="map-boot-off"><rect x="478" y="204" width="170" height="20" rx="6" /><text x="488" y="218" class="t s">Boot test: not in use</text></g>

      <!-- the pools: mirrored disk pairs; the app data on one, the backup copy on the other -->
      <g v-for="(p, i) in pools" :key="p.mount" class="item pool" role="button" tabindex="0" :aria-label="p.name + ', ' + p.state" :data-test="'map-pool-' + p.name" @click="$emit('go', { tab: 'home', path: 'home/disks' })" @keydown.enter="$emit('go', { tab: 'home', path: 'home/disks' })" @keydown.space.prevent="$emit('go', { tab: 'home', path: 'home/disks' })">
        <rect :x="288 + i * 196" y="236" width="184" :height="cardH" rx="12" :class="p.bad ? 'pbad' : ''" />
        <text :x="302 + i * 196" y="258" class="t b">{{ p.name }}</text><text :x="302 + i * 196" y="274" class="t s sub">{{ p.profile }} · {{ p.present }}/{{ p.devices }} disks</text>
        <g v-for="d in p.devices" :key="d"><rect :x="302 + i * 196 + (d - 1) * 78" y="286" width="66" height="30" rx="5" :class="'disk' + (d > p.present ? ' gone' : '')" /><path :d="G.disk" :transform="`translate(${309 + i * 196 + (d - 1) * 78} 291) scale(0.8)`" class="glyph" /><text :x="342 + i * 196 + (d - 1) * 78" y="306" class="t s">{{ d > p.present ? 'missing' : '' }}</text></g>
        <path v-if="p.devices > 1" :d="`M${335 + i * 196} 322 v8 h78 v-8`" class="mirror" /><text :x="374 + i * 196" y="346" class="t s c sub">mirrored</text>
        <circle :cx="456 + i * 196" cy="248" r="9" :class="'bd-' + (p.bad ? 'bad' : 'ok')" /><text :x="456 + i * 196" y="252" class="g">{{ p.bad ? '!' : '✓' }}</text>
      </g>
      <!-- what lives on each pool: the apps' data, the backup copy, the local media -->
      <template v-for="(list, i) in chips" :key="'c' + i"><template v-for="(kind, k) in list" :key="kind">
        <g v-if="kind === 'apps'" class="chipb" aria-hidden="true"><rect :x="302 + i * 196" :y="360 + k * 64" width="156" height="56" rx="8" /><text :x="314 + i * 196" :y="380 + k * 64" class="t s b">Apps' data</text><text :x="314 + i * 196" :y="396 + k * 64" class="t s sub">and the NAS settings</text><text :x="314 + i * 196" :y="410 + k * 64" class="t s sub">live here</text></g>
        <g v-else-if="kind === 'backup'" class="item" role="button" tabindex="0" aria-label="Backup copy of your apps and settings" data-test="map-local" @click="open('local')" @keydown.enter="open('local')" @keydown.space.prevent="open('local')"><rect :x="302 + i * 196" :y="360 + k * 64" width="156" height="56" rx="8" class="backup" /><text :x="314 + i * 196" :y="380 + k * 64" class="t s b">Backup copy</text><text :x="314 + i * 196" :y="396 + k * 64" class="t s sub">{{ short(local, 24) }}</text><text :x="314 + i * 196" :y="410 + k * 64" class="t s sub">{{ backupFacts }}</text><circle :cx="448 + i * 196" :cy="372 + k * 64" r="8" :class="'bd-' + local.badge" /><text :x="448 + i * 196" :y="376 + k * 64" class="g">{{ GLYPH[local.badge] }}</text></g>
        <g v-else class="item" role="button" tabindex="0" aria-label="Media library, local copy" data-test="map-media" @click="open('media')" @keydown.enter="open('media')" @keydown.space.prevent="open('media')"><rect :x="302 + i * 196" :y="360 + k * 64" width="156" height="56" rx="8" class="mediac" /><path :d="G.movie" :transform="`translate(${310 + i * 196} ${366 + k * 64}) scale(0.9)`" class="glyph" /><text :x="334 + i * 196" :y="380 + k * 64" class="t s b">Media library</text><text :x="314 + i * 196" :y="396 + k * 64" class="t s sub">{{ short(media, 24) }}</text><text :x="314 + i * 196" :y="410 + k * 64" class="t s sub">{{ media.hereSum }}</text><circle :cx="448 + i * 196" :cy="372 + k * 64" r="8" :class="'bd-' + media.badge" /><text :x="448 + i * 196" :y="376 + k * 64" class="g">{{ GLYPH[media.badge] }}</text></g>
      </template></template>
      <path v-if="local.use && appsPool && backupPool && appsPool.i !== backupPool.i" :d="`M${458 + appsPool.i * 196} ${388 + chipK(appsPool.i, 'apps') * 64} H${302 + backupPool.i * 196 - 2}`" :class="'line ' + cls(local)" marker-end="url(#arr)" data-test="line-local" />
      <g v-if="!media.use" class="item off" data-test="map-media-off"><rect x="288" :y="236 + cardH + 12" width="380" height="50" rx="12" /><path :d="G.movie" :transform="`translate(304 ${236 + cardH + 24}) scale(1.2)`" class="glyph" /><text x="344" :y="236 + cardH + 42" class="t s">Media library: not managed here yet</text></g>

      <!-- the cloud -->
      <g class="cloudg" aria-hidden="true"><rect x="788" y="64" width="200" height="226" rx="74" /><circle cx="842" cy="92" r="58" /><circle cx="920" cy="76" r="62" /><circle cx="962" cy="140" r="48" /></g>
      <path :d="G.cloud" transform="translate(800 24) scale(1.1)" class="glyph" /><text x="832" y="42" class="zt">Cloud (off-site)</text>
      <g v-if="flashcopy.use" class="item" role="button" tabindex="0" aria-label="Off-site copy of the boot flash" data-test="map-flashcopy" @click="open('flashcopy')" @keydown.enter="open('flashcopy')" @keydown.space.prevent="open('flashcopy')"><rect x="798" y="68" width="180" height="46" rx="8" /><text x="810" y="88" class="t s">Boot flash copy</text><text x="810" y="104" class="t s sub">{{ short(flashcopy, 24) }}</text><circle cx="962" cy="80" r="8" :class="'bd-' + flashcopy.badge" /><text x="962" y="84" class="g">{{ GLYPH[flashcopy.badge] }}</text></g>
      <g v-if="offsite.use" class="item" role="button" tabindex="0" aria-label="Off-site backups" data-test="map-offsite" @click="open('offsite')" @keydown.enter="open('offsite')" @keydown.space.prevent="open('offsite')"><rect x="798" y="130" width="180" height="46" rx="8" /><text x="810" y="150" class="t s">Backups</text><text x="810" y="166" class="t s sub">{{ short(offsite, 24) }}</text><circle cx="962" cy="142" r="8" :class="'bd-' + offsite.badge" /><text x="962" y="146" class="g">{{ GLYPH[offsite.badge] }}</text></g>
      <g v-if="media.use" class="item" role="button" tabindex="0" aria-label="Media in the cloud" data-test="map-media-cloud" @click="open('media')" @keydown.enter="open('media')" @keydown.space.prevent="open('media')"><rect x="798" y="192" width="180" height="46" rx="8" /><text x="810" y="212" class="t s">Media</text><text x="810" y="228" class="t s sub">{{ media.cloudSum || '' }}</text></g>

      <!-- the lines: what is copied where -->
      <path d="M244 300 H286" class="line data" marker-end="url(#arr)" data-test="line-data" />
      <path v-if="flashcopy.use" :class="'line ' + cls(flashcopy)" d="M728 86 H770 V91 H796" marker-end="url(#arr)" data-test="line-flash" />
      <path v-if="local.use && offsite.use && backupPool" :class="'line ' + cls(offsite)" :d="`M${458 + backupPool.i * 196} ${388 + chipK(backupPool.i, 'backup') * 64} H764 V153 H796`" marker-end="url(#arr)" data-test="line-offsite" />
      <path v-if="media.use && mediaPool" :class="'line ' + cls(media)" :d="`M${458 + mediaPool.i * 196} ${388 + chipK(mediaPool.i, 'media') * 64} H778 V215 H796`" marker-end="url(#arr)" data-test="line-media" />
    </svg>

    <!-- a phone: the same picture, drawn tall -->
    <svg v-else class="map phone" :viewBox="`0 0 360 ${phoneH}`" role="group" aria-label="A map of your NAS: its boot flashes, disks, backups and media library, your apps, and the off-site cloud" data-test="map-svg-phone">
      <defs><marker id="arr2" viewBox="0 0 10 10" refX="8" refY="5" markerWidth="11" markerHeight="11" markerUnits="userSpaceOnUse" orient="auto-start-reverse"><path d="M0 0L10 5L0 10z" fill="currentColor" /></marker></defs>
      <g class="item" role="button" tabindex="0" :aria-label="'Apps, ' + apps.length" data-test="stack-apps" @click="$emit('go', { tab: 'apps' })" @keydown.enter="$emit('go', { tab: 'apps' })" @keydown.space.prevent="$emit('go', { tab: 'apps' })"><rect x="8" y="8" width="344" :height="42 + Math.ceil(Math.min(apps.length, 12) / 3) * 32 + 4" rx="12" /><text x="22" y="30" class="t b">Apps ({{ apps.length }})</text><text x="338" y="30" class="t s sub" text-anchor="end">{{ upCount ? upCount + ' update' + (upCount === 1 ? '' : 's') + ' ready' : 'all up to date' }}</text></g>
      <g v-for="(a, i) in apps.slice(0, 12)" :key="a.name" class="item" role="button" tabindex="0" :aria-label="a.name" :data-test="'map-app-' + a.name" @click.stop="$emit('app', a.name)" @keydown.enter.stop="$emit('app', a.name)" @keydown.space.prevent.stop="$emit('app', a.name)">
        <rect :x="18 + (i % 3) * 110" :y="40 + Math.floor(i / 3) * 32" width="104" height="26" rx="13" class="pill" /><text :x="30 + (i % 3) * 110" :y="57 + Math.floor(i / 3) * 32" class="t s">{{ a.name.length > 11 ? a.name.slice(0, 10) + '…' : a.name }}</text>
        <circle v-if="a.update.available" :cx="94 + (i % 3) * 110" :cy="53 + Math.floor(i / 3) * 32" r="6" class="bd-note" /><circle v-else-if="a.attention" :cx="94 + (i % 3) * 110" :cy="53 + Math.floor(i / 3) * 32" r="6" class="bd-warn" />
      </g>

      <g :transform="`translate(0 ${shift})`">
        <path d="M180 56 V84" class="line data" marker-end="url(#arr2)" data-test="line-data" />
        <g class="zone"><rect x="24" y="88" width="306" :height="pcH + 212 + (media.use ? 0 : 52)" rx="14" /></g><text x="40" y="110" class="zt">Your NAS</text><path :d="G.nas" transform="translate(132 93) scale(0.8)" class="glyph" />
        <rect x="38" y="120" width="278" height="86" rx="12" class="chassis" />
        <g v-for="i in 4" :key="i"><rect :x="48 + (i - 1) * 66" y="130" width="58" height="52" rx="5" class="bay" /><rect :x="48 + (i - 1) * 66 + 16" y="170" width="26" height="5" rx="2.5" class="handle" /><circle :cx="48 + (i - 1) * 66 + 9" cy="139" r="2.5" class="led" /></g>
        <circle cx="296" cy="194" r="6" class="pwr" /><path :d="G.power" transform="translate(290 188) scale(0.5)" class="pwrg" /><path d="M48 192 H140" class="vent" />
        <!-- sticks plugged into the bottom edge -->
        <g class="item stick" role="button" tabindex="0" aria-label="Main boot flash" data-test="map-flash-main" @click="open('spare')" @keydown.enter="open('spare')" @keydown.space.prevent="open('spare')"><rect x="62" y="206" width="14" height="10" class="conn" /><rect x="66" y="208" width="2" height="4" class="pin" /><rect x="70" y="208" width="2" height="4" class="pin" /><rect x="50" y="216" width="38" height="46" rx="6" class="sbody" /><circle cx="69" cy="253" r="2.6" class="hole" /><text x="69" y="236" class="t s c wh">MOS</text></g>
        <g v-if="spare.use" class="item stick" role="button" tabindex="0" aria-label="Spare boot flash" data-test="map-flash-spare" @click="open('spare')" @keydown.enter="open('spare')" @keydown.space.prevent="open('spare')"><rect x="124" y="206" width="14" height="10" class="conn" /><rect x="128" y="208" width="2" height="4" class="pin" /><rect x="132" y="208" width="2" height="4" class="pin" /><rect x="108" y="216" width="46" height="46" rx="6" class="sbody" /><circle cx="131" cy="253" r="2.6" class="hole" /><text x="131" y="236" class="t s c wh">SPARE</text><circle cx="154" cy="216" r="8" :class="'bd-' + (spare.badge || 'ok')" /><text x="154" y="220" class="g">{{ GLYPH[spare.badge || 'ok'] }}</text></g>
        <g v-else class="item stick off" data-test="map-flash-spare-off"><rect x="124" y="206" width="14" height="10" class="conn" /><rect x="108" y="216" width="46" height="46" rx="6" class="sbody" /><text x="131" y="243" class="t s c">none</text></g>
        <path v-if="spare.use" d="M90 238 H106" class="line sync" marker-end="url(#arr2)" />
        <g v-if="boot.use" class="item" role="button" tabindex="0" aria-label="Weekly boot test" data-test="map-boot" @click="open('boot')" @keydown.enter="open('boot')" @keydown.space.prevent="open('boot')"><rect x="186" y="226" width="124" height="22" rx="6" /><text x="196" y="241" class="t s">Boot test</text><circle cx="296" cy="237" r="7" :class="'bd-' + (boot.badge || 'wait')" /><text x="296" y="241" class="g">{{ GLYPH[boot.badge || 'wait'] }}</text></g>
        <g v-else class="item off" data-test="map-boot-off"><rect x="186" y="226" width="124" height="22" rx="6" /><text x="196" y="241" class="t s">Boot test: off</text></g>
        <g v-for="(p, i) in pools" :key="p.mount" class="item pool" role="button" tabindex="0" :aria-label="p.name + ', ' + p.state" :data-test="'map-pool-' + p.name" @click="$emit('go', { tab: 'home', path: 'home/disks' })" @keydown.enter="$emit('go', { tab: 'home', path: 'home/disks' })" @keydown.space.prevent="$emit('go', { tab: 'home', path: 'home/disks' })">
          <rect :x="32 + i * 150" y="276" width="140" :height="pcH" rx="10" :class="p.bad ? 'pbad' : ''" />
          <text :x="42 + i * 150" y="296" class="t b">{{ p.name.replace('_raid1', '') }}</text><text :x="42 + i * 150" y="312" class="t s sub">{{ p.profile }} · {{ p.present }}/{{ p.devices }} disks</text>
          <g v-for="d in p.devices" :key="d"><rect :x="44 + i * 150 + (d - 1) * 62" y="322" width="54" height="26" rx="5" :class="'disk' + (d > p.present ? ' gone' : '')" /><path :d="G.disk" :transform="`translate(${49 + i * 150 + (d - 1) * 62} 325) scale(0.75)`" class="glyph" /><text :x="86 + i * 150 + (d - 1) * 62" y="339" class="t s c">{{ d > p.present ? '!' : '' }}</text></g>
          <path v-if="p.devices > 1" :d="`M${71 + i * 150} 352 v8 h62 v-8`" class="mirror" /><text :x="102 + i * 150" y="376" class="t s c sub">mirrored</text>
          <circle :cx="124 + i * 150" cy="288" r="8" :class="'bd-' + (p.bad ? 'bad' : 'ok')" /><text :x="124 + i * 150" y="292" class="g">{{ p.bad ? '!' : '✓' }}</text>
        </g>
        <template v-for="(list, i) in chips" :key="'c' + i"><template v-for="(kind, k) in list" :key="kind">
          <g v-if="kind === 'apps'" class="chipb" aria-hidden="true"><rect :x="40 + i * 150" :y="390 + k * 68" width="124" height="60" rx="8" /><text :x="50 + i * 150" :y="410 + k * 68" class="t s b">Apps' data</text><text :x="50 + i * 150" :y="426 + k * 68" class="t s sub">and NAS</text><text :x="50 + i * 150" :y="440 + k * 68" class="t s sub">settings</text></g>
          <g v-else-if="kind === 'backup'" class="item" role="button" tabindex="0" aria-label="Backup copy of your apps and settings" data-test="map-local" @click="open('local')" @keydown.enter="open('local')" @keydown.space.prevent="open('local')"><rect :x="40 + i * 150" :y="390 + k * 68" width="124" height="60" rx="8" class="backup" /><text :x="50 + i * 150" :y="410 + k * 68" class="t s b">Backup copy</text><text :x="50 + i * 150" :y="426 + k * 68" class="t s sub">{{ short(local, 19) }}</text><text :x="50 + i * 150" :y="440 + k * 68" class="t s sub">{{ backupFacts }}</text><circle :cx="154 + i * 150" :cy="400 + k * 68" r="7" :class="'bd-' + local.badge" /><text :x="154 + i * 150" :y="404 + k * 68" class="g">{{ GLYPH[local.badge] }}</text></g>
          <g v-else class="item" role="button" tabindex="0" aria-label="Media library, local copy" data-test="map-media" @click="open('media')" @keydown.enter="open('media')" @keydown.space.prevent="open('media')"><rect :x="40 + i * 150" :y="390 + k * 68" width="124" height="60" rx="8" class="mediac" /><path :d="G.movie" :transform="`translate(${46 + i * 150} ${394 + k * 68}) scale(0.75)`" class="glyph" /><text :x="68 + i * 150" :y="408 + k * 68" class="t s b">Media</text><text :x="50 + i * 150" :y="426 + k * 68" class="t s sub">{{ short(media, 19) }}</text><text :x="50 + i * 150" :y="440 + k * 68" class="t s sub">{{ media.hereSum }}</text><circle :cx="154 + i * 150" :cy="400 + k * 68" r="7" :class="'bd-' + media.badge" /><text :x="154 + i * 150" :y="404 + k * 68" class="g">{{ GLYPH[media.badge] }}</text></g>
        </template></template>
        <path v-if="local.use && appsPool && backupPool && appsPool.i !== backupPool.i" :d="`M${164 + appsPool.i * 150} ${420 + chipK(appsPool.i, 'apps') * 68} H${38 + backupPool.i * 150}`" :class="'line ' + cls(local)" marker-end="url(#arr2)" data-test="line-local" />
        <g v-if="!media.use" class="item off" data-test="map-media-off"><rect x="38" :y="276 + pcH + 10" width="278" height="40" rx="10" /><path :d="G.movie" :transform="`translate(50 ${276 + pcH + 18}) scale(1)`" class="glyph" /><text x="82" :y="276 + pcH + 35" class="t s">Media library: not managed here</text></g>

        <g :transform="`translate(0 ${cloudDy})`">
        <g class="cloudg" aria-hidden="true"><rect x="40" y="620" width="260" height="166" rx="60" /><circle cx="100" cy="624" r="48" /><circle cx="182" cy="610" r="58" /><circle cx="252" cy="630" r="44" /></g>
        <path :d="G.cloud" transform="translate(70 566) scale(1)" class="glyph" /><text x="98" y="584" class="zt">Cloud (off-site)</text>
        <g v-if="flashcopy.use" class="item" role="button" tabindex="0" aria-label="Off-site copy of the boot flash" data-test="map-flashcopy" @click="open('flashcopy')" @keydown.enter="open('flashcopy')" @keydown.space.prevent="open('flashcopy')"><rect x="52" y="598" width="236" height="44" rx="8" /><text x="64" y="618" class="t s">Boot flash copy</text><text x="64" y="634" class="t s sub">{{ short(flashcopy, 26) }}</text><circle cx="270" cy="610" r="8" :class="'bd-' + flashcopy.badge" /><text x="270" y="614" class="g">{{ GLYPH[flashcopy.badge] }}</text></g>
        <g v-if="offsite.use" class="item" role="button" tabindex="0" aria-label="Off-site backups" data-test="map-offsite" @click="open('offsite')" @keydown.enter="open('offsite')" @keydown.space.prevent="open('offsite')"><rect x="52" y="650" width="236" height="44" rx="8" /><text x="64" y="670" class="t s">Backups</text><text x="64" y="686" class="t s sub">{{ short(offsite, 26) }}</text><circle cx="270" cy="662" r="8" :class="'bd-' + offsite.badge" /><text x="270" y="666" class="g">{{ GLYPH[offsite.badge] }}</text></g>
        <g v-if="media.use" class="item" role="button" tabindex="0" aria-label="Media in the cloud" data-test="map-media-cloud" @click="open('media')" @keydown.enter="open('media')" @keydown.space.prevent="open('media')"><rect x="52" y="702" width="236" height="44" rx="8" /><text x="64" y="722" class="t s">Media</text><text x="64" y="738" class="t s sub">{{ media.cloudSum || '' }}</text></g>

        </g>
        <path v-if="flashcopy.use" :class="'line ' + cls(flashcopy)" :d="`M50 238 H14 V${620 + cloudDy} H50`" marker-end="url(#arr2)" data-test="line-flash" />
        <path v-if="local.use && offsite.use && backupPool" :class="'line ' + cls(offsite)" :d="`M${164 + backupPool.i * 150} ${420 + chipK(backupPool.i, 'backup') * 68} H340 V${672 + cloudDy} H290`" marker-end="url(#arr2)" data-test="line-offsite" />
        <path v-if="media.use && mediaPool" :class="'line ' + cls(media)" :d="`M${164 + mediaPool.i * 150} ${420 + chipK(mediaPool.i, 'media') * 68} H350 V${724 + cloudDy} H290`" marker-end="url(#arr2)" data-test="line-media" />
      </g>
    </svg>

    <TileSheet :tile="sheet" @close="sheet = null" @go="go" @hide="$emit('hide', $event)" />
    <v-btn size="x-small" variant="text" class="mt-2" prepend-icon="mdi-format-list-bulleted" data-test="map-list-btn" @click="list = !list">{{ list ? 'Hide the list' : 'Show the map as a list' }}</v-btn>
    <ul v-if="list" class="pl-5 text-body-2" data-test="map-list"><li v-for="t in tiles" :key="t.id">{{ t.label }}: {{ t.use ? BADGE[t.badge].text : 'not in use' }}</li><li v-for="p in pools" :key="p.mount">{{ p.name }}: {{ p.bad ? 'problem' : `${p.present} of ${p.devices} disks, ${p.profile}` }}</li></ul>
  </div>
</template>

<script setup>
import { ref, computed } from 'vue';
import TileSheet from './TileSheet.vue';
import { BADGE } from '../lib/badges.js';
import { G } from '../lib/glyphs.js';
import { fmtMediaBytes } from '../lib/media.js';

const props = defineProps({ tiles: Array, status: Object, apps: { type: Array, default: () => [] }, compact: Boolean });
const emit = defineEmits(['go', 'app', 'hide']);
const sheet = ref(null); const list = ref(false);
const GLYPH = { ok: '✓', run: '⟳', wait: '…', you: '☺', note: 'i', warn: '!', bad: '!' };
const tile = (id) => (props.tiles || []).find((t) => t.id === id) || { use: false, badge: null, lines: [], tested: 'none', sum: '' };
const spare = computed(() => tile('spare')); const boot = computed(() => tile('boot')); const local = computed(() => tile('local'));
const offsite = computed(() => tile('offsite')); const flashcopy = computed(() => tile('flashcopy')); const media = computed(() => tile('media'));
const shownApps = computed(() => props.apps.slice(0, 11));
const upCount = computed(() => props.apps.filter((a) => a.update.available).length);
const shift = computed(() => Math.ceil(Math.min(props.apps.length, 12) / 3) * 32 + 8);
const pools = computed(() => {
  const dp = (props.status && props.status.readiness && props.status.readiness.disks && props.status.readiness.disks.pools) || [];
  const sp = (props.status && props.status.snapshots && props.status.snapshots.summary && props.status.snapshots.summary.pools) || [];
  return dp.slice(0, 2).map((p) => { const x = sp.find((q) => q.mount === p.mount) || {}; return { mount: p.mount, name: p.mount.split('/').pop(), devices: Math.min(p.devices, 4), present: p.present, profile: p.data_profile || '', bad: p.missing > 0 || p.present < p.devices || (x.device_errors || 0) > 0 || /^(single|raid0)$/i.test(p.data_profile || ''), state: p.missing ? 'missing a disk' : 'ok' }; });
});
// which pool holds the apps' data, and which holds the local backup copy (from the folders they are in)
const under = (path, mount) => !!path && (path === mount || path.startsWith(`${mount}/`));
const appsPool = computed(() => {
  const pol = (props.status && props.status.snapshots && props.status.snapshots.summary && props.status.snapshots.summary.policies) || [];
  const i = pools.value.findIndex((p) => pol.some((x) => under(x.path, p.mount))); return i < 0 ? null : { i };
});
const backupPool = computed(() => {
  const d = ((props.status && props.status.destinations) || []).find((x) => x.role === 'local' && x.path);
  const i = d ? pools.value.findIndex((p) => under(d.path, p.mount)) : -1;
  return i >= 0 ? { i } : (pools.value.length > 1 ? { i: pools.value.length - 1 } : null);
});
const mediaPool = computed(() => {
  if (!media.value.use) return null;
  const path = (props.status && props.status.media && props.status.media.health && props.status.media.health.staging && props.status.media.health.staging.path) || '';
  const i = pools.value.findIndex((p) => under(path, p.mount)); return i >= 0 ? { i } : (pools.value.length ? { i: pools.value.length - 1 } : null);
});
// what is drawn inside each pool: apps' data, the backup copy, the local media
const chips = computed(() => pools.value.map((p, i) => {
  const c = []; if (appsPool.value && appsPool.value.i === i) c.push('apps'); if (local.value.use && backupPool.value && backupPool.value.i === i) c.push('backup'); if (media.value.use && mediaPool.value && mediaPool.value.i === i) c.push('media'); return c;
}));
const chipK = (i, kind) => Math.max(0, (chips.value[i] || []).indexOf(kind));
const maxChips = computed(() => Math.max(1, ...chips.value.map((c) => c.length)));
const cardH = computed(() => 128 + maxChips.value * 64);
const wideH = computed(() => Math.max(560, 236 + cardH.value + 74));
const pcH = computed(() => 114 + maxChips.value * 68 + 8);
const cloudDy = computed(() => pcH.value + (media.value.use ? 0 : 52) - 262);
const phoneH = computed(() => 800 + shift.value + cloudDy.value);
const backupFacts = computed(() => {
  const r = props.status && props.status.backup && props.status.backup.destinations; const l = r && Object.entries(r).find(([id]) => ((props.status.destinations || []).find((d) => d.id === id) || {}).role === 'local');
  const st = l && l[1].stats; return st && st.size_bytes ? `${fmtMediaBytes(st.size_bytes)} · ${st.snapshots} points` : '';
});
const short = (t, n = 30) => { const x = (t.sum || (t.lines && t.lines[0]) || '').replace(/\s+/g, ' '); return x.length > n ? `${x.slice(0, n - 1)}…` : x; };
// a line carries the state of the copy it shows: solid = last copy fine, moving dashes = copying now, broken = failed
const cls = (t) => ({ ok: 'ok', run: 'run', wait: 'wait', note: 'note', warn: 'warn', bad: 'bad' }[t.badge] || 'wait');
function open(id) { sheet.value = { ...tile(id), id }; }
function go(l) { sheet.value = null; emit('go', l); }
</script>

<style scoped>
.map { width: 100%; height: auto; display: block; color: rgb(var(--v-theme-on-surface)); font-family: inherit; }
.zone rect { fill: rgba(var(--v-theme-on-surface), 0.05); stroke: rgba(var(--v-border-color), 0.6); stroke-width: 1.5; }
.zt { font-size: 15px; font-weight: 600; fill: currentColor; }
.glyph { fill: currentColor; opacity: 0.8; }
.chassis { fill: rgba(var(--v-theme-on-surface), 0.14); stroke: rgba(var(--v-border-color), 0.9); stroke-width: 2; }
.bay { fill: rgba(var(--v-theme-on-surface), 0.1); stroke: rgba(var(--v-border-color), 0.7); }
.handle { fill: rgba(var(--v-theme-on-surface), 0.35); }
.vent { stroke: rgba(var(--v-border-color), 0.8); stroke-width: 2; stroke-linecap: round; fill: none; }
.led { fill: rgb(var(--v-theme-success)); }
.pwr { fill: none; stroke: rgba(var(--v-border-color), 0.9); stroke-width: 1.5; } .pwrg { fill: currentColor; opacity: 0.7; }
.item rect, .pool rect { fill: rgb(var(--v-theme-surface)); stroke: rgba(var(--v-border-color), 0.7); stroke-width: 1.5; cursor: pointer; }
.item { cursor: pointer; outline: none; }
.item:hover rect, .item:focus-visible rect { stroke: rgb(var(--v-theme-primary)); stroke-width: 2.5; }
.item.off rect { stroke-dasharray: 4 3; fill: transparent; opacity: 0.6; }
.item.off text { opacity: 0.6; }
.stick .sbody { fill: rgb(var(--v-theme-primary)); stroke: none; }
.stick .conn { fill: #cfd3d8; stroke: #8a9099; stroke-width: 1; }
.stick .pin { fill: #5b6068; stroke: none; }
.stick .hole { fill: rgb(var(--v-theme-surface)); }
.stick.off .sbody { fill: transparent; stroke: rgba(var(--v-border-color), 0.7); stroke-dasharray: 4 3; }
.wh { fill: #fff; }
.pool rect.pbad { stroke: rgb(var(--v-theme-error)); stroke-width: 2.5; }
.disk { fill: rgba(var(--v-theme-on-surface), 0.14) !important; stroke: rgba(var(--v-border-color), 0.7); }
.disk.gone { stroke: rgb(var(--v-theme-error)) !important; stroke-dasharray: 4 3; fill: transparent !important; }
.mirror { fill: none; stroke: rgba(var(--v-border-color), 1); stroke-width: 2; }
.chipb rect { fill: rgba(var(--v-theme-primary), 0.14); stroke: rgba(var(--v-theme-primary), 0.6); stroke-width: 1.5; }
.item rect.mediac { fill: rgba(var(--v-theme-info), 0.12); stroke: rgb(var(--v-theme-info)); }
.item rect.backup { fill: rgba(var(--v-theme-success), 0.16); stroke: rgb(var(--v-theme-success)); }
.t { font-size: 14px; fill: currentColor; } .t.s { font-size: 12px; } .t.b { font-weight: 600; } .t.c { text-anchor: middle; } .sub { opacity: 0.78; }
.g { font-size: 11px; font-weight: 700; text-anchor: middle; fill: #fff; }
.pill { fill: rgb(var(--v-theme-surface)); }
.cloudg { fill: rgb(var(--v-theme-on-surface)); opacity: 0.16; }
.phone { max-width: 420px; margin: 0 auto; }
.line { fill: none; stroke-width: 2.5; color: rgba(var(--v-border-color), 1); stroke: currentColor; }
.line.data { stroke-dasharray: 2 5; }
.line.ok { color: rgb(var(--v-theme-success)); } .line.note { color: rgb(var(--v-theme-info)); } .line.warn { color: rgb(var(--v-theme-warning)); }
.line.bad { color: rgb(var(--v-theme-error)); stroke-dasharray: 10 8; } .line.wait { stroke-dasharray: 6 6; }
.line.run { color: rgb(var(--v-theme-primary)); stroke-dasharray: 8 6; animation: flow 1s linear infinite; }
.line.sync { color: rgb(var(--v-theme-primary)); stroke-dasharray: 3 3; }
@keyframes flow { to { stroke-dashoffset: -28; } }
@media (prefers-reduced-motion: reduce) { .line.run { animation: none; } }
.bd-ok { fill: rgb(var(--v-theme-success)); } .bd-run { fill: rgb(var(--v-theme-primary)); }
.bd-note { fill: rgb(var(--v-theme-info)); } .bd-warn { fill: rgb(var(--v-theme-warning)); }
.bd-bad { fill: rgb(var(--v-theme-error)); } .bd-wait, .bd-you { fill: rgba(var(--v-border-color), 1); }
</style>
