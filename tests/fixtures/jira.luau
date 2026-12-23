--!nocheck
-- Synthetic Jira fixtures: every name, key, id and URL is invented; shapes match twg -o json.
return {
	query = {
		["apiVersion"] = "v2",
		["command"] = "jira.workitem.query",
		["request"] = {
			["jql"] = "assignee = currentUser() AND statusCategory != Done ORDER BY updated DESC",
			["site"] = "example.atlassian.net",
			["maxResults"] = 4,
		},
		["data"] = {
			["issues"] = { {
					["id"] = "10001",
					["key"] = "DEMO-101",
					["self"] = "https://example.atlassian.net/rest/api/3/issue/10001",
					["url"] = "https://example.atlassian.net/browse/DEMO-101",
					["summary"] = "Sample issue 1",
					["status"] = {
						["id"] = "10114",
						["name"] = "In Development",
						["statusCategory"] = {
							["key"] = "indeterminate",
							["name"] = "In Progress",
						},
					},
					["issueType"] = {
						["id"] = "10101",
						["name"] = "Task",
					},
					["priority"] = {
						["id"] = "3",
						["name"] = "Medium",
					},
					["assignee"] = {
						["accountId"] = "demo-account-01",
						["displayName"] = "Alex Example",
					},
					["reporter"] = {
						["accountId"] = "demo-account-01",
						["displayName"] = "Alex Example",
					},
					["project"] = {
						["id"] = "10000",
						["key"] = "DEMO",
						["name"] = "Demo Project",
					},
					["created"] = "2026-01-01T14:24:11.308+1100",
					["updated"] = "2026-01-02T14:07:45.214+1100",
				}, {
					["id"] = "10002",
					["key"] = "DEMO-102",
					["self"] = "https://example.atlassian.net/rest/api/3/issue/10002",
					["url"] = "https://example.atlassian.net/browse/DEMO-102",
					["summary"] = "Sample issue 2",
					["status"] = {
						["id"] = "10114",
						["name"] = "In Development",
						["statusCategory"] = {
							["key"] = "indeterminate",
							["name"] = "In Progress",
						},
					},
					["issueType"] = {
						["id"] = "10004",
						["name"] = "Bug",
					},
					["priority"] = {
						["id"] = "3",
						["name"] = "Medium",
					},
					["assignee"] = {
						["accountId"] = "demo-account-01",
						["displayName"] = "Alex Example",
					},
					["reporter"] = {
						["accountId"] = "demo-account-01",
						["displayName"] = "Alex Example",
					},
					["project"] = {
						["id"] = "10000",
						["key"] = "DEMO",
						["name"] = "Demo Project",
					},
					["created"] = "2026-01-03T19:47:24.715+1100",
					["updated"] = "2026-01-04T18:31:45.851+1100",
				}, {
					["id"] = "10003",
					["key"] = "DEMO-103",
					["self"] = "https://example.atlassian.net/rest/api/3/issue/10003",
					["url"] = "https://example.atlassian.net/browse/DEMO-103",
					["summary"] = "Sample issue 3",
					["status"] = {
						["id"] = "10114",
						["name"] = "In Development",
						["statusCategory"] = {
							["key"] = "indeterminate",
							["name"] = "In Progress",
						},
					},
					["issueType"] = {
						["id"] = "10102",
						["name"] = "Sub-task",
					},
					["priority"] = {
						["id"] = "3",
						["name"] = "Medium",
					},
					["assignee"] = {
						["accountId"] = "demo-account-01",
						["displayName"] = "Alex Example",
					},
					["reporter"] = {
						["accountId"] = "demo-account-01",
						["displayName"] = "Alex Example",
					},
					["project"] = {
						["id"] = "10000",
						["key"] = "DEMO",
						["name"] = "Demo Project",
					},
					["created"] = "2026-01-03T19:43:56.149+1100",
					["updated"] = "2026-01-03T19:48:05.239+1100",
				}, {
					["id"] = "10004",
					["key"] = "DEMO-104",
					["self"] = "https://example.atlassian.net/rest/api/3/issue/10004",
					["url"] = "https://example.atlassian.net/browse/DEMO-104",
					["summary"] = "Sample issue 4",
					["status"] = {
						["id"] = "10114",
						["name"] = "In Development",
						["statusCategory"] = {
							["key"] = "indeterminate",
							["name"] = "In Progress",
						},
					},
					["issueType"] = {
						["id"] = "10205",
						["name"] = "Story",
					},
					["priority"] = {
						["id"] = "3",
						["name"] = "Medium",
					},
					["assignee"] = {
						["accountId"] = "demo-account-01",
						["displayName"] = "Alex Example",
					},
					["reporter"] = {
						["accountId"] = "demo-account-01",
						["displayName"] = "Alex Example",
					},
					["project"] = {
						["id"] = "10000",
						["key"] = "DEMO",
						["name"] = "Demo Project",
					},
					["created"] = "2026-01-03T18:36:04.340+1100",
					["updated"] = "2026-01-03T19:09:55.695+1100",
				} },
		},
		["pageInfo"] = {
			["hasNextPage"] = true,
			["nextCursor"] = "example-cursor",
		},
		["meta"] = {
			["resourceClass"] = "entity",
			["sourceMode"] = "native",
			["resourceType"] = "jira.workitem",
			["backend"] = "agg",
			["meta"] = {
				["resourceClass"] = "entity",
				["sourceMode"] = "rest",
				["apiVersion"] = "rest-v3",
				["resourceType"] = "jira.workitem",
			},
		},
	},
	search = {
		["apiVersion"] = "v2",
		["command"] = "jira.workitem.search",
		["request"] = {
			["jql"] = "text ~ \"login\" ORDER BY updated DESC",
			["site"] = "example.atlassian.net",
			["maxResults"] = 3,
		},
		["data"] = {
			["issues"] = { {
					["id"] = "10005",
					["key"] = "DEMO-105",
					["self"] = "https://example.atlassian.net/rest/api/3/issue/10005",
					["url"] = "https://example.atlassian.net/browse/DEMO-105",
					["summary"] = "Sample issue 5",
					["status"] = {
						["id"] = "10852",
						["name"] = "Waiting for L2 Support",
						["statusCategory"] = {
							["key"] = "indeterminate",
							["name"] = "In Progress",
						},
					},
					["issueType"] = {
						["id"] = "10862",
						["name"] = "DOS",
					},
					["priority"] = {
						["id"] = "1",
						["name"] = "Highest",
					},
					["assignee"] = {
						["accountId"] = "demo-account-02",
						["displayName"] = "Sam Example",
					},
					["reporter"] = {
						["accountId"] = "demo-account-03",
						["displayName"] = "Pat Example",
					},
					["project"] = {
						["id"] = "10000",
						["key"] = "DEMO",
						["name"] = "Demo Project",
					},
					["created"] = "2026-01-01T09:58:34.179+1100",
					["updated"] = "2026-01-02T16:47:19.804+1100",
				}, {
					["id"] = "10006",
					["key"] = "DEMO-106",
					["self"] = "https://example.atlassian.net/rest/api/3/issue/10006",
					["url"] = "https://example.atlassian.net/browse/DEMO-106",
					["summary"] = "Sample issue 6",
					["status"] = {
						["id"] = "10126",
						["name"] = "Deployed",
						["statusCategory"] = {
							["key"] = "done",
							["name"] = "Done",
						},
					},
					["issueType"] = {
						["id"] = "10101",
						["name"] = "Task",
					},
					["priority"] = {
						["id"] = "3",
						["name"] = "Medium",
					},
					["assignee"] = {
						["accountId"] = "demo-account-04",
						["displayName"] = "Jordan Example",
					},
					["reporter"] = {
						["accountId"] = "demo-account-04",
						["displayName"] = "Jordan Example",
					},
					["project"] = {
						["id"] = "10000",
						["key"] = "DEMO",
						["name"] = "Demo Project",
					},
					["created"] = "2026-01-03T12:58:05.754+1100",
					["updated"] = "2026-01-02T14:08:16.679+1100",
				}, {
					["id"] = "10007",
					["key"] = "DEMO-107",
					["self"] = "https://example.atlassian.net/rest/api/3/issue/10007",
					["url"] = "https://example.atlassian.net/browse/DEMO-107",
					["summary"] = "Sample issue 7",
					["status"] = {
						["id"] = "10115",
						["name"] = "In Review",
						["statusCategory"] = {
							["key"] = "indeterminate",
							["name"] = "In Progress",
						},
					},
					["issueType"] = {
						["id"] = "10101",
						["name"] = "Task",
					},
					["priority"] = {
						["id"] = "3",
						["name"] = "Medium",
					},
					["assignee"] = {
						["accountId"] = "demo-account-05",
						["displayName"] = "Riley Example",
					},
					["reporter"] = {
						["accountId"] = "demo-account-05",
						["displayName"] = "Riley Example",
					},
					["project"] = {
						["id"] = "10000",
						["key"] = "DEMO",
						["name"] = "Demo Project",
					},
					["created"] = "2026-01-04T14:36:12.613+1100",
					["updated"] = "2026-01-02T14:05:42.849+1100",
				} },
		},
		["pageInfo"] = {
			["hasNextPage"] = true,
			["nextCursor"] = "example-cursor",
		},
		["meta"] = {
			["resourceClass"] = "entity",
			["sourceMode"] = "native",
			["resourceType"] = "jira.workitem",
			["backend"] = "agg",
			["meta"] = {
				["resourceClass"] = "entity",
				["sourceMode"] = "rest",
				["apiVersion"] = "rest-v3",
				["resourceType"] = "jira.workitem",
			},
		},
	},
	unassigned = {
		["apiVersion"] = "v2",
		["command"] = "jira.workitem.query",
		["request"] = {
			["jql"] = "assignee is EMPTY ORDER BY updated DESC",
			["site"] = "example.atlassian.net",
			["maxResults"] = 2,
		},
		["data"] = {
			["issues"] = { {
					["id"] = "10008",
					["key"] = "DEMO-108",
					["self"] = "https://example.atlassian.net/rest/api/3/issue/10008",
					["url"] = "https://example.atlassian.net/browse/DEMO-108",
					["summary"] = "Sample issue 8",
					["status"] = {
						["id"] = "10851",
						["name"] = "Waiting for Developer",
						["statusCategory"] = {
							["key"] = "new",
							["name"] = "To Do",
						},
					},
					["issueType"] = {
						["id"] = "10862",
						["name"] = "DOS",
					},
					["priority"] = {
						["id"] = "4",
						["name"] = "Low",
					},
					["reporter"] = {
						["accountId"] = "demo-account-06",
						["displayName"] = "Casey Example",
					},
					["project"] = {
						["id"] = "10000",
						["key"] = "DEMO",
						["name"] = "Demo Project",
					},
					["created"] = "2026-01-02T17:29:08.959+1100",
					["updated"] = "2026-01-02T17:35:45.118+1100",
				}, {
					["id"] = "10009",
					["key"] = "DEMO-109",
					["self"] = "https://example.atlassian.net/rest/api/3/issue/10009",
					["url"] = "https://example.atlassian.net/browse/DEMO-109",
					["summary"] = "Sample issue 9",
					["status"] = {
						["id"] = "10851",
						["name"] = "Waiting for Developer",
						["statusCategory"] = {
							["key"] = "new",
							["name"] = "To Do",
						},
					},
					["issueType"] = {
						["id"] = "10862",
						["name"] = "DOS",
					},
					["priority"] = {
						["id"] = "4",
						["name"] = "Low",
					},
					["reporter"] = {
						["accountId"] = "demo-account-06",
						["displayName"] = "Casey Example",
					},
					["project"] = {
						["id"] = "10000",
						["key"] = "DEMO",
						["name"] = "Demo Project",
					},
					["created"] = "2026-01-02T17:34:08.701+1100",
					["updated"] = "2026-01-02T17:35:40.146+1100",
				} },
		},
		["pageInfo"] = {
			["hasNextPage"] = true,
			["nextCursor"] = "example-cursor",
		},
		["meta"] = {
			["resourceClass"] = "entity",
			["sourceMode"] = "native",
			["resourceType"] = "jira.workitem",
			["backend"] = "agg",
			["meta"] = {
				["resourceClass"] = "entity",
				["sourceMode"] = "rest",
				["apiVersion"] = "rest-v3",
				["resourceType"] = "jira.workitem",
			},
		},
	},
	get = {
		["apiVersion"] = "v2",
		["command"] = "jira.workitem.get",
		["request"] = {
			["issueIdOrKey"] = "DEMO-101",
			["site"] = "example.atlassian.net",
		},
		["data"] = { {
				["expand"] = "renderedFields,names,schema,operations,editmeta,changelog,versionedRepresentations",
				["id"] = "10001",
				["self"] = "https://example.atlassian.net/rest/api/3/issue/10001",
				["key"] = "DEMO-101",
				["issuetype"] = {
					["self"] = "https://example.atlassian.net/rest/api/3/issuetype/10101",
					["id"] = "10101",
					["description"] = "A task that needs to be done.",
					["name"] = "Task",
					["subtask"] = false,
					["avatarId"] = 10318,
					["hierarchyLevel"] = 0,
				},
				["components"] = {},
				["project"] = {
					["self"] = "https://example.atlassian.net/rest/api/3/project/10154",
					["id"] = "10000",
					["key"] = "DEMO",
					["name"] = "Demo Project",
					["projectTypeKey"] = "software",
					["simplified"] = false,
				},
				["description"] = {
					["type"] = "doc",
					["version"] = 1,
					["content"] = {},
				},
				["fixVersions"] = {},
				["statusCategory"] = {
					["self"] = "https://example.atlassian.net/rest/api/3/statuscategory/4",
					["id"] = 4,
					["key"] = "indeterminate",
					["colorName"] = "yellow",
					["name"] = "In Progress",
				},
				["timetracking"] = {},
				["attachment"] = {},
				["summary"] = "Sample issue 1",
				["watches"] = {
					["self"] = "",
					["watchCount"] = 2,
					["isWatching"] = true,
				},
				["creator"] = {
					["self"] = "https://example.atlassian.net/rest/api/3/user?accountId=demo-account-01",
					["accountId"] = "demo-account-01",
					["displayName"] = "Alex Example",
					["active"] = true,
					["timeZone"] = "UTC",
					["accountType"] = "atlassian",
				},
				["subtasks"] = {},
				["created"] = "2026-01-01T14:24:11.308+1100",
				["reporter"] = {
					["self"] = "https://example.atlassian.net/rest/api/3/user?accountId=demo-account-01",
					["accountId"] = "demo-account-01",
					["displayName"] = "Alex Example",
					["active"] = true,
					["timeZone"] = "UTC",
					["accountType"] = "atlassian",
				},
				["priority"] = {
					["self"] = "https://example.atlassian.net/rest/api/3/priority/3",
					["name"] = "Medium",
					["id"] = "3",
				},
				["labels"] = { "lb_bau" },
				["votes"] = {
					["self"] = "",
					["votes"] = 0,
					["hasVoted"] = false,
				},
				["issuelinks"] = {},
				["comment"] = {
					["comments"] = {},
					["self"] = "",
					["maxResults"] = 1,
					["total"] = 1,
					["startAt"] = 0,
				},
				["worklog"] = {
					["startAt"] = 0,
					["maxResults"] = 20,
					["total"] = 0,
					["worklogs"] = {},
				},
				["assignee"] = {
					["self"] = "https://example.atlassian.net/rest/api/3/user?accountId=demo-account-01",
					["accountId"] = "demo-account-01",
					["displayName"] = "Alex Example",
					["active"] = true,
					["timeZone"] = "UTC",
					["accountType"] = "atlassian",
				},
				["updated"] = "2026-01-02T14:07:45.214+1100",
				["status"] = {
					["self"] = "https://example.atlassian.net/rest/api/3/status/10114",
					["description"] = "This status is managed internally by JIRA Software",
					["name"] = "In Development",
					["id"] = "10114",
					["statusCategory"] = {
						["self"] = "https://example.atlassian.net/rest/api/3/statuscategory/4",
						["id"] = 4,
						["key"] = "indeterminate",
						["colorName"] = "yellow",
						["name"] = "In Progress",
					},
				},
				["url"] = "https://example.atlassian.net/browse/DEMO-101",
			} },
		["meta"] = {
			["resourceClass"] = "entity",
			["sourceMode"] = "native",
			["resourceType"] = "jira.workitem",
			["backend"] = "agg",
			["meta"] = {
				["resourceClass"] = "entity",
				["sourceMode"] = "rest",
				["apiVersion"] = "rest-v3",
				["resourceType"] = "jira.workitem",
			},
			["acquisition"] = {
				["requested"] = 1,
				["returned"] = 1,
				["succeeded"] = 1,
				["failed"] = 0,
				["omitted"] = 0,
				["truncated"] = 0,
			},
			["evidence"] = {
				["provenance"] = {
					["source"] = "teamwork-graph",
				},
				["coverage"] = {
					["status"] = "complete",
					["covered"] = { "DEMO-101" },
				},
				["truncation"] = {
					["truncated"] = false,
				},
			},
		},
	},
}
