(() => {
  let activeIntro;
  const waitLimit = 15000;

  window.playFarmmantraIntro = () => {
    if (activeIntro) return activeIntro.promise;

    const template = document.getElementById('farmmantra-intro');
    const dialog = template?.content.firstElementChild?.cloneNode(true);
    if (!dialog) return Promise.resolve();
    const video = dialog.querySelector('video');
    const playButton = dialog.querySelector('[data-intro-play]');
    const soundButton = dialog.querySelector('[data-intro-sound]');
    let resolveIntro;
    const promise = new Promise((resolve) => { resolveIntro = resolve; });
    const listeners = new AbortController();
    const { signal } = listeners;
    let timer;

    const finish = () => {
      if (activeIntro?.promise !== promise) return;
      activeIntro = undefined;
      clearTimeout(timer);
      listeners.abort();
      video.pause();
      video.removeAttribute('src');
      video.load();
      dialog.close();
      dialog.remove();
      resolveIntro();
    };
    activeIntro = { promise, finish };

    const watchBuffering = () => {
      clearTimeout(timer);
      timer = setTimeout(finish, waitLimit);
    };

    const startPlayback = async () => {
      playButton.hidden = true;
      watchBuffering();
      try {
        video.muted = false;
        await video.play();
      } catch (error) {
        if (signal.aborted) return;
        if (error.name !== 'NotAllowedError') {
          finish();
          return;
        }
        try {
          video.muted = true;
          await video.play();
        } catch (fallbackError) {
          if (signal.aborted) return;
          if (fallbackError.name !== 'NotAllowedError') {
            finish();
            return;
          }
          clearTimeout(timer);
          playButton.hidden = false;
          playButton.focus();
        }
      }
    };

    const updateSoundButton = () => {
      soundButton.textContent = video.muted ? 'Turn on sound' : 'Mute';
    };
    video.addEventListener('playing', () => {
      clearTimeout(timer);
      playButton.hidden = true;
      soundButton.hidden = false;
      updateSoundButton();
    }, { signal });
    video.addEventListener('waiting', watchBuffering, { signal });
    video.addEventListener('ended', finish, { signal });
    video.addEventListener('error', finish, { signal });
    video.addEventListener('volumechange', updateSoundButton, { signal });
    playButton.addEventListener('click', startPlayback, { signal });
    soundButton.addEventListener('click', () => {
      video.muted = !video.muted;
    }, { signal });
    dialog.querySelector('[data-intro-skip]').addEventListener('click', finish, { signal });
    dialog.addEventListener('cancel', (event) => {
      event.preventDefault();
      finish();
    }, { signal });

    document.body.append(dialog);
    try {
      dialog.showModal();
      video.src = new URL('media/farmmantra_intro.mp4', document.baseURI).href;
      startPlayback();
    } catch {
      finish();
    }
    return promise;
  };

  window.cancelFarmmantraIntro = () => activeIntro?.finish();
})();
