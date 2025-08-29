@description('the location where all resources will be deployed')
param location string = resourceGroup().location

@description ('virtual network name')
param vnetName string

@description('API server subnet')
param apiServerSubnetName string

@description('cluster subnet name')
param clusterSubnetName string 

@description('The Network Security Group for the subnet')
param apiServerNsgName string

@description('The name given to the user assigned permission')
param uaiName string

@description('The name given to the automatic aks cluster')
param aksClusterName string

var addressPrefix = '172.19.0.0/16'
var apiServerSubnetPrefix = '172.19.0.0/28'
var clusterSubnetPrefix = '172.19.1.0/24'

var networkContributorRoleId = resourceId('Microsoft.Authorization/roleDefinitions', '4d97b98b-1d4f-4787-a291-c67834d212e7')

resource apiServerNsg 'Microsoft.Network/networkSecurityGroups@2024-05-01' = {
  name: apiServerNsgName
  location: location
  properties: {
    securityRules: [
      {
        name: 'AllowClusterToApiServer'
        properties:{
          access: 'Allow'
          direction: 'Inbound'
          priority: 100
          protocol: 'Tcp'
          sourcePortRange: '*'
          destinationPortRanges: ['443', '4443']
          sourceAddressPrefix: clusterSubnetPrefix
          destinationAddressPrefix: apiServerSubnetPrefix
        }
      }
      {
        name: 'AllowAzureLoadBalancerToAPiServer'
        properties:{
          access:'Allow'
          direction:'Inbound'
          priority: 200
          protocol: 'Tcp'
          sourcePortRange: '*'
          sourceAddressPrefix: 'AzureLoadBalancer'
          destinationAddressPrefix: apiServerSubnetPrefix
          destinationPortRange: '*'
        }
      }

    ]
  }
}


resource vnet 'Microsoft.Network/virtualNetworks@2024-05-01' = {
  name: vnetName
  location: location
  properties:{
    addressSpace: {
      addressPrefixes: [ addressPrefix ]
    }
    subnets: [
      {
        name:apiServerSubnetName
        properties: {
          addressPrefix: apiServerSubnetPrefix
          networkSecurityGroup:{
            id: apiServerNsg.id
          }
          delegations: [
            {
              name: 'aks-delegation'
              properties: {
                serviceName: 'Microsoft.ContainerService/managedClusters'
              }
            }
          ]
        }
      }
      {
        name:clusterSubnetName
        properties: {
          addressPrefix: clusterSubnetPrefix
        }
      }
    ]
  }
}

resource clusterSubnet 'Microsoft.Network/virtualNetworks/subnets@2024-05-01' existing = {
  parent: vnet
  name: clusterSubnetName
}

resource uai 'Microsoft.ManagedIdentity/userAssignedIdentities@2023-01-31' = {
  name: uaiName
  location: location
} 

resource networkContributorRoleAssignment 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(resourceGroup().id, vnet.id, networkContributorRoleId)
  scope:vnet
  properties: {
    principalId: uai.properties.principalId
    roleDefinitionId: networkContributorRoleId
    principalType: 'ServicePrincipal'
  }
}

resource aks 'Microsoft.ContainerService/managedClusters@2024-05-01' = {
  name: aksClusterName
  location: location
  sku: {
    name: 'Base'
    tier: 'Free'

  }
  properties: {
    dnsPrefix: 'aks-auto-wv-01'
    agentPoolProfiles: [
      {
        name: 'systempool'
        mode: 'System'
        count: 1
        vnetSubnetID: clusterSubnet.id
        vmSize: 'Standard_B2s'
        osDiskType: 'Managed'
      }
    ]
    apiServerAccessProfile: {
      enablePrivateCluster: false
        authorizedIPRanges: [
          '5.161.215.151/32' 
      ]
    }    
    networkProfile: {
      outboundType: 'loadBalancer'
    }
  }
  identity:{
    type: 'UserAssigned'
    userAssignedIdentities: {
      '${uai.id}': {}
    }
  }
}
