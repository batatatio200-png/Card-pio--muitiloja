package com.tiobatata.tv

import androidx.lifecycle.LiveData
import androidx.lifecycle.MutableLiveData
import androidx.lifecycle.ViewModel

sealed interface PlayerState {
    data object Connecting : PlayerState
    data object Ready : PlayerState
    data class Failed(val message: String) : PlayerState
}

/** UI state only; repository owns navigation policy. A retry always starts from the fixed trusted URL. */
class PlayerViewModel : ViewModel() {
    private val repository = PlayerRepository()
    private val mutableState = MutableLiveData<PlayerState>(PlayerState.Connecting)
    val state: LiveData<PlayerState> = mutableState

    fun load() { mutableState.value = PlayerState.Connecting }
    fun retry() = load()
    fun onPageStarted(url: String?) {
        if (!repository.mayNavigate(url)) mutableState.postValue(PlayerState.Failed("Blocked untrusted navigation"))
    }
    fun onPageFinished(url: String?) {
        if (!repository.mayNavigate(url)) mutableState.postValue(PlayerState.Failed("Blocked untrusted navigation"))
        else mutableState.postValue(PlayerState.Ready)
    }
    fun onMainFrameError(url: String?) {
        if (url == null || repository.mayNavigate(url)) mutableState.postValue(PlayerState.Failed("Player unavailable. Check the network and retry."))
    }
    fun onTlsFailure() { mutableState.postValue(PlayerState.Failed("Secure connection failed. Check the network and retry.")) }
    fun entryUrl(): String = repository.entryUrl()
}

internal class PlayerRepository {
    fun entryUrl(): String = "${SecurityRules.ORIGIN}/tv.html"
    fun mayNavigate(url: String?): Boolean = SecurityRules.isTrustedUrl(url)
}
