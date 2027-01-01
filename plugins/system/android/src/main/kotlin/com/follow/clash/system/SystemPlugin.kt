package com.follow.clash.system

import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding

class SystemPlugin : FlutterPlugin, ActivityAware {
    private lateinit var links: OpenedLinks

    private lateinit var installedApps: InstalledApps

    private lateinit var permissions: Permissions

    private lateinit var device: Device

    private lateinit var certificates: Certificates

    private val requests = ActivityRequests()

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        val context = binding.applicationContext
        val packages = PackageResolver(context.packageManager, context.packageName)
        links = OpenedLinks(binding.binaryMessenger)
        installedApps = InstalledApps(binding.binaryMessenger, context, packages)
        permissions = Permissions(binding.binaryMessenger, context, requests, packages)
        device = Device(binding) { requests.activity }
        certificates = Certificates(binding.binaryMessenger, context) { requests.activity }
    }

    suspend fun requestNotifications(): PermissionAnswer = permissions.requestNotifications()

    suspend fun requestLocalNetwork(): Boolean = permissions.requestLocalNetwork()

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        links.close()
        installedApps.close()
        permissions.close()
        device.close()
        certificates.close()
        requests.abandon()
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        links.onAttachedToActivity(binding)
        attach(binding)
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) {
        links.onReattachedToActivityForConfigChanges(binding)
        attach(binding)
    }

    override fun onDetachedFromActivityForConfigChanges() {
        links.onDetachedFromActivityForConfigChanges()
        detach()
    }

    override fun onDetachedFromActivity() {
        links.onDetachedFromActivity()
        detach()
        requests.abandon()
    }

    private fun attach(binding: ActivityPluginBinding) {
        requests.attach(binding)
        device.attach(binding.activity)
    }

    private fun detach() {
        requests.activity?.let(device::detach)
        requests.detach()
    }
}
